import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/members.dart";

typedef CheckedProposal = ({
  SignedRoster signed,
  Roster roster,
  LockKey by,
  IList<LockKey> valid,
  Deployment? network,
});

final checkedProposal = Store<CheckedProposal?>.accum((ctx) {
  // The answer is kept, not only the fact of the check: a check that
  // Concurrency.restart cancelled still finishes but its yield is dropped,
  // so the same listing heard again yields the kept answer.
  ({
    ({SignedRoster proposal, SignedRoster? current, Deployment at}) asked,
    CheckedProposal? answer,
  })?
  checked;

  Stream<Edit<CheckedProposal?>> check(Listing listed) async* {
    final at = ctx.read(deployment);
    if (listed case ListingListed(:final SignedRoster proposal)
        when at != null) {
      final current = ctx.read(trusted)?.signed;
      final asked = (proposal: proposal, current: current, at: at);
      if (checked case (asked: final held, :final answer) when held == asked) {
        yield (_) => answer;
        return;
      }
      final verified = await proposal.proposed(
        current: current,
        deployment: at,
        tunnel: tunnel(ctx),
      );
      final answer = verified == null
          ? null
          : (
              signed: proposal,
              roster: verified.roster,
              by: verified.by,
              valid: verified.valid,
              network: verified.network,
            );
      checked = (asked: asked, answer: answer);
      yield (_) => answer;
    } else {
      yield (_) => null;
    }
  }

  ctx
    ..on(listing).restart(check)
    ..on(trusted).restart((_) => check(ctx.read(listing)));
  return null;
});

final actionRunning = Store<bool>.derive(
  (ctx) => switch (listing(ctx)) {
    ListingListed(:final working) => working != null,
    _ => false,
  },
);
