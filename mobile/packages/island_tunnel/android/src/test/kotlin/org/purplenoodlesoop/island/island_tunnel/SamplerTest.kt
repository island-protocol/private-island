package org.purplenoodlesoop.island.island_tunnel

import org.purplenoodlesoop.island.island_tunnel.Sampler.Peer
import org.purplenoodlesoop.island.island_tunnel.Sampler.SILENT_AFTER
import org.purplenoodlesoop.island.island_tunnel.Sampler.Transition.Alive
import org.purplenoodlesoop.island.island_tunnel.Sampler.Transition.Forgotten
import org.purplenoodlesoop.island.island_tunnel.Sampler.Transition.Handshook
import org.purplenoodlesoop.island.island_tunnel.Sampler.Transition.Moved
import org.purplenoodlesoop.island.island_tunnel.Sampler.Transition.Silent
import org.purplenoodlesoop.island.island_tunnel.Sampler.sample

// The rules of a link, alive, silent and forgotten, in milliseconds. Plain
// Kotlin with no Android or test library, so it runs with kotlinc alone:
//   kotlinc src/main/kotlin/.../Sampler.kt src/test/kotlin/.../SamplerTest.kt -include-runtime -d sampler.jar && java -jar sampler.jar
private val cases = mutableListOf<Pair<String, () -> Unit>>()

private fun case(name: String, body: () -> Unit) {
    cases += name to body
}

private fun <T> expect(actual: T, expected: T) = check(actual == expected) { "expected $expected, got $actual" }

private val peers =
    listOf(
        Peer("peer1", 0, "192.0.2.1:51820"),
        Peer("peer2", 99_000_000, null),
        Peer("peer3", 40_000_000, "[2001:db8::1]:7"),
        Peer("peer4", 0, null),
    )

fun main() {
    case("the sampler publishes nothing when nothing changed") {
        listOf(100_000_000L, 100_500_000L).forEach { now ->
            val first = sample(now, peers, emptyMap()).first
            expect(sample(now, peers, first).second, emptyList())
        }
    }
    case("a handshake after silence is alive") {
        val before = 5_000_000L
        val now = before + 3 * SILENT_AFTER
        val fresh = now - SILENT_AFTER + 1
        val silent = sample(now, listOf(Peer("home", before)), emptyMap()).first
        expect(sample(now, listOf(Peer("home", fresh)), silent).second, listOf(Handshook("home", fresh), Alive("home")))
    }
    case("180 s without a handshake is silent") {
        val handshake = 7_000_000L
        val peer = Peer("edge", handshake)
        val alive = sample(handshake + 1_000, listOf(peer), emptyMap()).first
        expect(sample(handshake + SILENT_AFTER - 1, listOf(peer), alive).second, emptyList())
        val late = handshake + SILENT_AFTER
        val (silent, transitions) = sample(late, listOf(peer), alive)
        expect(transitions, listOf(Silent("edge")))
        expect(sample(late + 1, listOf(peer), silent).second, emptyList())
    }
    case("a new endpoint is published once") {
        val now = 1_000_000L
        val sampled = sample(now, listOf(Peer("hub", 0, "192.0.2.1:1")), emptyMap()).first
        val (moved, transitions) = sample(now, listOf(Peer("hub", 0, "198.51.100.7:2")), sampled)
        expect(transitions, listOf(Moved("hub", "198.51.100.7:2")))
        expect(sample(now + 1, listOf(Peer("hub", 0, "198.51.100.7:2")), moved).second, emptyList())
    }
    case("a peer first seen without a handshake has 180 s before it is silent") {
        val first = 15_000_000L
        listOf(0L, first - SILENT_AFTER).forEach { handshake ->
            val peer = Peer("member", handshake)
            val (seen, transitions) = sample(first, listOf(peer), emptyMap())
            expect(transitions, if (handshake > 0) listOf(Handshook("member", handshake)) else emptyList())
            val (waiting, quiet) = sample(first + SILENT_AFTER - 1, listOf(peer), seen)
            expect(quiet, emptyList())
            expect(sample(first + SILENT_AFTER, listOf(peer), waiting).second, listOf(Silent("member")))
        }
    }
    case("a recreated peer has the 180 s again") {
        val handshake = 3_000_000L
        val recreated = handshake + 2 * SILENT_AFTER
        val alive = sample(handshake, listOf(Peer("member", handshake)), emptyMap()).first
        val (fresh, transitions) = sample(recreated, listOf(Peer("member", 0)), alive)
        expect(transitions, emptyList())
        expect(sample(recreated + SILENT_AFTER - 1, listOf(Peer("member", 0)), fresh).second, emptyList())
        expect(sample(recreated + SILENT_AFTER, listOf(Peer("member", 0)), fresh).second, listOf(Silent("member")))
    }
    case("a removed peer is published once as forgotten") {
        val now = 100_000_000L
        peers.forEach { gone ->
            val rest = peers.filter { it.key != gone.key }
            val (removed, transitions) = sample(now, rest, sample(now, peers, emptyMap()).first)
            expect(transitions, listOf(Forgotten(gone.key)))
            expect(sample(now, rest, removed).second, emptyList())
        }
    }
    case("a cleared endpoint is published once as forgotten") {
        val now = 100_000_000L
        listOf(0L, 50_000_000L, now).forEach { handshake ->
            val known = sample(now, listOf(Peer("member", handshake, "192.0.2.1:9")), emptyMap()).first
            val (cleared, transitions) = sample(now, listOf(Peer("member", handshake)), known)
            expect(transitions, listOf(Forgotten("member")))
            expect(sample(now, listOf(Peer("member", handshake)), cleared).second, emptyList())
        }
    }
    // The core's re-enrolment case, as far as the sampler goes: the same key
    // removed and added again without an endpoint or a handshake publishes that
    // the old peer is gone, sampled apart or within one sample. (Its pairing
    // hints and `revives`/`concerning` are the edge's publishing policy, which
    // has no counterpart on Android.)
    case("a re-created key without a handshake is published as forgotten") {
        val now = 100_000_000L
        val member = Peer("member", 50_000_000L, "192.0.2.1:9")
        val again = Peer("member", 0)
        val known = sample(now, listOf(member), emptyMap()).first
        val (gone, removed) = sample(now, emptyList(), known)
        expect(removed, listOf(Forgotten("member")))
        expect(sample(now, listOf(again), gone).second, emptyList())
        expect(sample(now, listOf(again), known).second, listOf(Forgotten("member")))
    }
    // What a sample pushes to the app (Sampler.pushes), with null endpoints as
    // the plugin reads them in production.
    fun step(now: Long, peers: List<Peer>, before: Map<String, Sampler.Seen>) =
        sample(now, peers, before).let { (after, transitions) -> after to Sampler.pushes(before, after, transitions) }
    val now = 100_000_000L
    val recent = now - 10_000L
    case("a sampled removal pushes the link as 0") {
        val known = step(now, listOf(Peer("home", recent), Peer("edge", recent)), emptyMap()).first
        expect(step(now + 5_000, listOf(Peer("edge", recent)), known).second, listOf("home" to 0L))
    }
    case("a peer added again after its removal pushes nothing until its 180 s pass, then 0") {
        val known = step(now, listOf(Peer("home", recent)), emptyMap()).first
        val (gone, removed) = step(now + 5_000, emptyList(), known)
        expect(removed, listOf("home" to 0L))
        val (again, added) = step(now + 10_000, listOf(Peer("home", 0)), gone)
        expect(added, emptyList())
        expect(step(now + 10_000 + SILENT_AFTER - 1, listOf(Peer("home", 0)), again).second, emptyList())
        expect(step(now + 10_000 + SILENT_AFTER, listOf(Peer("home", 0)), again).second, listOf("home" to 0L))
    }
    case("a handshake reset within one sample pushes the link as 0") {
        val known = step(now, listOf(Peer("home", recent), Peer("edge", recent)), emptyMap()).first
        val (reset, pushed) = step(now + 5_000, listOf(Peer("home", 0), Peer("edge", recent)), known)
        expect(pushed, listOf("home" to 0L))
        expect(step(now + 10_000, listOf(Peer("home", 0), Peer("edge", recent)), reset).second, emptyList())
        expect(step(now + 5_000 + SILENT_AFTER, listOf(Peer("home", 0), Peer("edge", recent)), reset).second, listOf("home" to 0L, "edge" to recent))
    }
    case("nothing changed pushes nothing") {
        val known = step(now, listOf(Peer("home", recent), Peer("edge", 0)), emptyMap()).first
        expect(step(now + 5_000, listOf(Peer("home", recent), Peer("edge", 0)), known).second, emptyList())
    }
    case("a new handshake pushes it") {
        val known = step(now, listOf(Peer("home", recent)), emptyMap()).first
        expect(step(now + 5_000, listOf(Peer("home", now + 1_000)), known).second, listOf("home" to now + 1_000))
    }
    case("silence pushes the last handshake") {
        val known = step(now, listOf(Peer("home", recent)), emptyMap()).first
        expect(step(recent + SILENT_AFTER, listOf(Peer("home", recent)), known).second, listOf("home" to recent))
    }
    var failed = 0
    cases.forEach { (name, body) ->
        val outcome = runCatching(body)
        println("${if (outcome.isSuccess) "ok  " else "FAIL"} $name${outcome.exceptionOrNull()?.let { ": ${it.message}" }.orEmpty()}")
        if (outcome.isFailure) failed++
    }
    println("${cases.size - failed} of ${cases.size} passed")
    if (failed > 0) kotlin.system.exitProcess(1)
}
