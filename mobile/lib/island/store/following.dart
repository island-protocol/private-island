import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:flutter_foreground_task/flutter_foreground_task.dart";
import "package:island/app/name.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/follow/streams.dart";
import "package:island/follow/task.dart";
import "package:island/follow/wake.dart";
import "package:island/island/model/held.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/sampler.dart";
import "package:island/logs/store/shipping.dart";
import "package:island/ssh/store/ssh_store.dart";
import "package:island_tunnel/island_tunnel.dart";

final followAsked = Event<void>();
final followStopped = Event<void>();
final leaveAsked = Event<void>();
final statusReceived = Event<Object>();
final statusAsked = Event<void>();
final systemAsked = Event<void>();

final system = Store<TunnelState?>.accum((ctx) {
  ctx
    ..read(linkSampler)
    ..on(systemAsked).drop((_) async* {
      try {
        systemRead(ctx, (state: await tunnel(ctx).state()));
      } on Object catch (error) {
        note(ctx, "follow", "reading the system's tunnel: ${described(error)}");
      }
    })
    ..on(statusAsked).run((_) => systemAsked(ctx))
    ..on(deviceWoke).run((_) => systemAsked(ctx))
    ..on(tunnelRead).run((_) => systemAsked(ctx))
    ..on(systemRead).queue((read) async* {
      final state = read.state;
      yield (_) => state;
      try {
        if (state != null && state.up && !await tunnel(ctx).wanted()) {
          note(
            ctx,
            "follow",
            "the system shows the tunnel ${state.name} while island is off: "
                "stopping it",
          );
          await tunnel(ctx).down();
          systemAsked(ctx);
        }
      } on Object catch (error) {
        note(ctx, "follow", "reading the system's tunnel: ${described(error)}");
      }
    });
  systemAsked(ctx);
  return null;
});

final following = Store<Status>.accum((ctx) {
  void received(Object data) => statusReceived(ctx, data);
  final inProcess = !Platform.isAndroid;
  if (!inProcess) {
    FlutterForegroundTask.addTaskDataCallback(received);
  }
  ctx.read(linkSampler);
  var none = false;
  var on = false;
  void shown() {
    final current = ctx.read(plan);
    if (on && inProcess && current != null) {
      statusReceived(
        ctx,
        current.message(
          failure: ctx.read(applied).failure,
          pairing: ctx.read(pairing),
          restart: ctx.read(restart),
        ),
      );
    }
  }

  ctx
    ..on(ctx.dispose).run((_) {
      if (!inProcess) {
        FlutterForegroundTask.removeTaskDataCallback(received);
      }
    })
    ..on(plan).run((_) => shown())
    ..on(applied).run((_) => shown())
    ..on(pairing).run((_) => shown())
    ..on(restart).run((_) => shown())
    ..on(held).parallel((kept) async* {
      if (kept is! HeldMember) {
        none = none || kept is HeldNone;
        return;
      }
      final joined = none;
      none = false;
      if (joined || await tunnel(ctx).wanted()) {
        followAsked(ctx);
      } else {
        note(ctx, "follow", "island starts off, as the owner left it");
      }
    })
    ..on(statusAsked).run((_) {
      if (!on) {
        return;
      }
      if (inProcess) {
        sampleAsked(ctx);
        shown();
      } else {
        FlutterForegroundTask.sendDataToTask(Status.asked);
      }
    })
    ..on(statusReceived).parallel((data) async* {
      if (on) {
        yield (_) => Status.fromMessage(data);
      }
    })
    ..on(followAsked).drop((_) async* {
      if (ctx.current is! StatusRunning) {
        yield (_) => const Status.working("Connecting…");
      }
      if (!inProcess) {
        await FlutterForegroundTask.requestNotificationPermission();
      }
      if (!await tunnel(ctx).prepare()) {
        note(ctx, "follow", "the system did not allow the VPN");
        yield (_) => const Status.stopped();
        return;
      }
      await tunnel(ctx).setWanted(on: true);
      on = true;
      if (inProcess) {
        ctx
          ..read(active)
          ..read(linkSampler)
          ..read(wakeChain);
        activeSet(ctx, true);
        ctx
          ..read(streams)
          ..read(applied)
          ..read(ladderClock)
          ..read(kept)
          ..read(rotation)
          ..read(pairing)
          ..read(hubRoster)
          ..read(homeDigest)
          ..read(homeDirectory)
          ..read(sshAccess)
          ..read(logShipping);
        shown();
      } else if (await FlutterForegroundTask.isRunningService) {
        final saved = await FlutterForegroundTask.getData<String>(
          key: Status.savedAs,
        );
        if (saved != null && ctx.current is! StatusRunning) {
          yield (_) => Status.saved(saved);
        }
        await FlutterForegroundTask.updateService(callback: followTask);
        FlutterForegroundTask.sendDataToTask(Status.asked);
      } else {
        await FlutterForegroundTask.startService(
          serviceId: 7400,
          notificationTitle: appName,
          notificationText: "Following home",
          callback: followTask,
        );
      }
      sampleAsked(ctx);
    })
    ..on(followStopped).drop((_) async* {
      yield (_) => const Status.working("Disconnecting…");
      on = false;
      await tunnel(ctx).setWanted(on: false);
      activeSet(ctx, false);
      if (!inProcess) {
        await FlutterForegroundTask.stopService();
      }
      await tunnel(ctx).down();
      sampleAsked(ctx);
      yield (_) => const Status.stopped();
    });
  ctx.on(leaveAsked).drop((_) async* {
    yield (_) => const Status.working("Leaving the island…");
    on = false;
    await tunnel(ctx).setWanted(on: false);
    activeSet(ctx, false);
    if (!inProcess) {
      await FlutterForegroundTask.stopService();
    }
    await tunnel(ctx).down();
    sampleAsked(ctx);
    await keeper(ctx).forget();
    heldChanged(ctx, const Held.none());
    yield (_) => const Status.stopped();
  });
  return const Status.stopped();
});
