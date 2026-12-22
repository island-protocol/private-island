{-# LANGUAGE TemplateHaskell #-}

module Dial
  ( dialTests
  ) where

import Data.Foldable (for_)
import Data.List (isSubsequenceOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromJust, mapMaybe)
import Data.Text qualified as T
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Island.Core.Candidate (near, parseIp, rehomes)
import Island.Core.Dump (Endpoint (..), PeerState (..))
import Island.Core.Sampler (Seen, sample)
import Island.Core.WireGuard (IpAddress)
import Island.Server.Dial (Event (..), Home (..), Round (..), advance, described, dialable, giveUpAfter, trying)

dialTests :: Group
dialTests = $$discover

v4 :: Int -> Int -> T.Text
v4 c d = T.intercalate "." (fmap (T.pack . show) [192, 168, c, d])

genHome :: Gen (Int, [T.Text])
genHome = do
  c <- Gen.int (Range.linear 0 9)
  pure (c, [v4 c 5, "203.0.113.1", "fd00:" <> T.pack (show c) <> "::5"])

genCandidate :: Int -> Gen Endpoint
genCandidate c = do
  host <-
    Gen.choice
      [ v4 c <$> Gen.int (Range.linear 1 254)
      , v4 <$> Gen.int (Range.linear 10 20) <*> Gen.int (Range.linear 1 254)
      , (\d -> "fd00:" <> T.pack (show c) <> "::" <> T.pack (show d)) <$> Gen.int (Range.linear 1 99)
      , (\d -> "fd00:99:1::" <> T.pack (show d)) <$> Gen.int (Range.linear 1 99)
      , pure "172.17.0.1"
      ]
  Endpoint host <$> Gen.word16 (Range.linear 1 65535)

genReported :: Int -> Gen [Endpoint]
genReported c = Gen.list (Range.linear 0 8) (genCandidate c)

own :: [T.Text] -> [IpAddress]
own = mapMaybe parseIp

prop_home_dials_only_candidates_on_its_own_subnets :: Property
prop_home_dials_only_candidates_on_its_own_subnets = property do
  (c, addresses) <- forAll genHome
  reported <- forAll (genReported c)
  let chosen = dialable (own addresses) reported
  assert (chosen `isSubsequenceOf` reported)
  for_ chosen \candidate -> do
    let address = fromJust (parseIp candidate.host)
    assert (any (`near` address) (own addresses))
    assert (address `notElem` own addresses)
  for_ [candidate | candidate <- reported, candidate `notElem` chosen] \candidate ->
    assert (maybe True (\address -> address `elem` own addresses || not (any (`near` address) (own addresses))) (parseIp candidate.host))

prop_home_never_dials_while_the_handshake_is_fresh :: Property
prop_home_never_dials_while_the_handshake_is_fresh = property do
  (c, addresses) <- forAll genHome
  reported <- forAll (genReported c)
  now <- forAll (Gen.integral (Range.linear 1_000_000 2_000_000))
  handshake <- forAll (Gen.integral (Range.linear (now - 179) now))
  changed <- forAll Gen.bool
  advance (Home now changed (own addresses)) (linked handshake now) (Just (reported, handshake)) Nothing === (Nothing, [])

prop_after_180_s_of_silence_home_dials_each_candidate_in_reported_order_then_gives_up :: Property
prop_after_180_s_of_silence_home_dials_each_candidate_in_reported_order_then_gives_up = property do
  (c, addresses) <- forAll genHome
  reported <- forAll (genReported c)
  now <- forAll (Gen.integral (Range.linear 1_000_000 2_000_000))
  silence <- forAll (Gen.integral (Range.linear 180 (giveUpAfter - 200)))
  let handshake = now - silence
      tries = dialable (own addresses) reported
      walk at previous = case advance (Home at False (own addresses)) (linked handshake at) (Just (reported, handshake)) previous of
        (Just pass, events) | Just _ <- trying pass -> events <> walk (at + 10) (Just pass)
        (_, events) -> events
      expected = [Dialling at (Just (now + 10 * fromIntegral index - handshake)) | (index, at) <- zip [0 :: Int ..] tries]
  walk now Nothing === (if null tries then [] else expected <> [Unanswered])

prop_a_peer_wireguard_starts_afresh_is_dialled_only_180_s_later_and_never_taken_as_answering :: Property
prop_a_peer_wireguard_starts_afresh_is_dialled_only_180_s_later_and_never_taken_as_answering = property do
  (c, addresses) <- forAll genHome
  first <- forAll (genNeighbour c)
  rest <- forAll (Gen.list (Range.linear 0 7) (genNeighbour c))
  let reported = first : rest
  handshake <- forAll (Gen.integral (Range.linear 1_000_000 2_000_000))
  restarted <- forAll (Gen.integral (Range.linear handshake (handshake + 400)))
  after <- forAll (Gen.integral (Range.linear 0 400))
  let now = restarted + after
      seen = fromJust (Map.lookup "member" (foldl (\before (at, latest) -> fst (sample at [PeerState "member" Nothing latest] before)) Map.empty [(handshake, handshake), (restarted, 0), (now, 0)]))
      dialling = now - restarted >= 180
  advance (Home now False (own addresses)) seen (Just (reported, handshake)) Nothing
    === (if dialling then (Just Round{tries = reported, index = 0, since = now}, [Dialling first (Just after)]) else (Nothing, []))
  let trying' = Round{tries = reported, index = 0, since = now - 3}
  assert (Answered first `notElem` snd (advance (Home now False (own addresses)) seen (Just (reported, handshake)) (Just trying')))

prop_each_candidate_gets_ten_seconds :: Property
prop_each_candidate_gets_ten_seconds = property do
  (c, addresses) <- forAll genHome
  first <- forAll (genNeighbour c)
  rest <- forAll (Gen.list (Range.linear 0 7) (genNeighbour c))
  let reported = first : rest
  now <- forAll (Gen.integral (Range.linear 1_000_000 2_000_000))
  early <- forAll (Gen.integral (Range.linear 0 9))
  let handshake = now - 200
      pass = begin now (own addresses) handshake reported
  advance (Home (now + early) False (own addresses)) (linked handshake (now + early)) (Just (reported, handshake)) (Just pass) === (Just pass, [])

prop_a_handshake_ends_the_dialling :: Property
prop_a_handshake_ends_the_dialling = property do
  (c, addresses) <- forAll genHome
  first <- forAll (genNeighbour c)
  rest <- forAll (Gen.list (Range.linear 0 7) (genNeighbour c))
  let reported = first : rest
  now <- forAll (Gen.integral (Range.linear 1_000_000 2_000_000))
  let handshake = now - 200
      pass = begin now (own addresses) handshake reported
  advance (Home (now + 3) False (own addresses)) (linked (now + 2) (now + 3)) (Just (reported, handshake)) (Just pass) === (Nothing, [Answered first])

prop_home_tries_again_two_minutes_later_or_when_its_network_changes :: Property
prop_home_tries_again_two_minutes_later_or_when_its_network_changes = property do
  (c, addresses) <- forAll genHome
  first <- forAll (genNeighbour c)
  rest <- forAll (Gen.list (Range.linear 0 7) (genNeighbour c))
  let reported = first : rest
  spentAt <- forAll (Gen.integral (Range.linear 1_000_000 2_000_000))
  after <- forAll (Gen.integral (Range.linear 0 300))
  let handshake = spentAt - 500
      tries = dialable (own addresses) reported
      spent = Round{tries, index = length tries, since = spentAt}
      at = spentAt + after
      begun = (Just Round{tries, index = 0, since = at}, [Dialling first (Just (at - handshake))])
  advance (Home at False (own addresses)) (linked handshake at) (Just (reported, handshake)) (Just spent) === (if after >= 120 then begun else (Just spent, []))
  advance (Home at True (own addresses)) (linked handshake at) (Just (reported, handshake)) (Just spent) === begun

prop_home_stops_a_day_after_the_last_handshake_until_the_member_reports :: Property
prop_home_stops_a_day_after_the_last_handshake_until_the_member_reports = property do
  (c, addresses) <- forAll genHome
  first <- forAll (genNeighbour c)
  rest <- forAll (Gen.list (Range.linear 0 7) (genNeighbour c))
  let reported = first : rest
  now <- forAll (Gen.integral (Range.linear 1_000_000 2_000_000))
  handshake <- forAll (Gen.integral (Range.linear (now - 3 * giveUpAfter) (now - giveUpAfter)))
  reportedAt <- forAll (Gen.integral (Range.linear (handshake - 100) handshake))
  changed <- forAll Gen.bool
  let previous = Round{tries = reported, index = 0, since = now - 5}
  advance (Home now changed (own addresses)) (linked handshake now) (Just (reported, reportedAt)) (Just previous) === (Nothing, [])
  fst (advance (Home now changed (own addresses)) (linked handshake now) (Just (reported, now - 60)) Nothing) /== Nothing

prop_the_log_names_the_member_and_the_candidate :: Property
prop_the_log_names_the_member_and_the_candidate = withTests 1 $ property do
  let at = Endpoint "192.168.1.160" 51841
  described "phone" (Dialling at (Just 180)) === "dialling phone on 192.168.1.160:51841: no handshake for 180 s"
  described "phone" (Answered at) === "phone answered on 192.168.1.160:51841"
  described "phone" Unanswered === "phone did not answer on its LAN"

prop_a_member_keeps_homes_lan_endpoint_while_its_handshake_holds :: Property
prop_a_member_keeps_homes_lan_endpoint_while_its_handshake_holds = property do
  now <- forAll (Gen.integral (Range.linear 1_000_000 2_000_000))
  handshake <- forAll (Gen.integral (Range.linear (now - 400) now))
  let public = Endpoint "203.0.113.1" 51820
      other = Endpoint "203.0.113.2" 51820
  rehomes now handshake (Just public) public === (now - handshake >= 180)
  assert (rehomes now handshake (Just other) public)
  assert (rehomes now handshake Nothing public)

linked :: Integer -> Integer -> Seen
linked handshake at = fromJust (Map.lookup "member" (foldl (\before moment -> fst (sample moment [PeerState "member" Nothing handshake] before)) Map.empty [handshake, at]))

begin :: Integer -> [IpAddress] -> Integer -> [Endpoint] -> Round
begin now addresses handshake reported = fromJust (fst (advance (Home now False addresses) (linked handshake now) (Just (reported, handshake)) Nothing))

genNeighbour :: Int -> Gen Endpoint
genNeighbour c = Endpoint (v4 c 21) <$> Gen.word16 (Range.linear 1 65535)
