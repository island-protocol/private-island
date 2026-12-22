module Island.Server.Dial
  ( Home (..)
  , Round (..)
  , Event (..)
  , giveUpAfter
  , dialable
  , advance
  , trying
  , wakeIn
  , described
  , keepDialling
  ) where

import Control.Concurrent.Async (withAsync)
import Control.Concurrent.STM (atomically, check, newTVarIO, orElse, readTVar, readTVarIO, registerDelay, writeTVar)
import Control.Monad (void, (>=>))
import Data.Either (fromRight)
import Data.Foldable (for_)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing, listToMaybe)
import Data.Text qualified as T
import Island.Core.Candidate (near, parseIp, restFor, tryFor)
import Island.Core.Dump (Endpoint (..), renderEndpoint)
import Island.Core.Mesh (fresh)
import Island.Core.Roster (Admitted (..), admissible)
import Island.Core.Sampler (Seen (..))
import Island.Core.WireGuard (IpAddress)
import Island.Server.Config (Agent (..))
import Island.Server.Env (Clock (..), Journal (..), systemClock)
import Island.Server.Hub (Hub (..))
import Island.Server.Kernel (localAddresses)
import Island.Server.NetworkEvents (onNetworkEvents)
import Island.Server.Roster (Trust (..))
import Island.Server.Sampler (Sampler (..), heard, listen)
import Island.Server.Wg (Wg (..), describeWgError)

data Round = Round
  { tries :: [Endpoint]
  , index :: Int
  , since :: Integer
  }
  deriving stock (Eq, Show)

data Home = Home
  { now :: Integer
  , changed :: Bool
  , own :: [IpAddress]
  }
  deriving stock (Eq, Show)

data Event
  = Dialling Endpoint (Maybe Integer)
  | Answered Endpoint
  | Unanswered
  deriving stock (Eq, Show)

giveUpAfter :: Integer
giveUpAfter = 86_400

dialable :: [IpAddress] -> [Endpoint] -> [Endpoint]
dialable own = filter \candidate -> case parseIp candidate.host of
  Just address -> address `notElem` own && any (`near` address) own
  Nothing -> False

trying :: Round -> Maybe Endpoint
trying pass = listToMaybe (drop pass.index pass.tries)

advance :: Home -> Seen -> Maybe ([Endpoint], Integer) -> Maybe Round -> (Maybe Round, [Event])
advance Home{now, changed, own} seen reported previous
  | fresh now seen.handshake = (Nothing, [Answered at | Just at <- [previous >>= trying]])
  | otherwise = case tries of
      first : _ | now - max quiet reportedAt < giveUpAfter -> case previous of
        Just pass
          | not changed && pass.tries == tries && isJust (trying pass) ->
              if now - pass.since >= tryFor then onward pass else (previous, [])
          | not changed && isNothing (trying pass) && now - pass.since < restFor -> (previous, [])
        _ | seen.silent -> (Just Round{tries, index = 0, since = now}, [dialling first])
        _ -> (Nothing, [])
      _ -> (Nothing, [])
 where
  tries = foldMap (dialable own . fst) reported
  reportedAt = maybe 0 snd reported
  quiet = max seen.since seen.handshake
  onward pass =
    let next = pass{index = pass.index + 1, since = now}
     in (Just next, maybe [Unanswered] (pure . dialling) (trying next))
  dialling at = Dialling at (if quiet > 0 then Just (now - quiet) else Nothing)

wakeIn :: Integer -> [Round] -> Integer
wakeIn now passes = max 1 (foldr min tryFor [pass.since + (if isJust (trying pass) then tryFor else restFor) - now | pass <- passes])

described :: T.Text -> Event -> T.Text
described name = \case
  Dialling at silence -> "dialling " <> name <> " on " <> renderEndpoint at <> ": " <> maybe "no handshake yet" (\seconds -> "no handshake for " <> T.pack (show seconds) <> " s") silence
  Answered at -> name <> " answered on " <> renderEndpoint at
  Unanswered -> name <> " did not answer on its LAN"

keepDialling :: Hub -> IO ()
keepDialling hub = do
  changed <- newTVarIO True
  listener <- listen hub.sampler
  let go passes = do
        moved <- atomically (readTVar changed <* writeTVar changed False)
        addresses <- fromRight [] <$> localAddresses hub.config.interface
        now <- systemClock.now
        members <- readTVarIO hub.members
        reports <- readTVarIO hub.reports
        links <- readTVarIO hub.sampler.sampled
        let stepped =
              [ (member, advance Home{now, changed = moved, own = addresses} seen (Map.lookup member.publicKey reports) (Map.lookup member.publicKey passes))
              | member <- members
              , Just seen <- [Map.lookup member.publicKey links]
              ]
        for_ stepped \(member, (_, events)) -> for_ events (act member)
        let after = Map.fromList [(member.publicKey, pass) | (member, (Just pass, _)) <- stepped]
        backstop <- registerDelay (fromIntegral (wakeIn now (Map.elems after)) * 1_000_000)
        atomically (void (heard listener) `orElse` (readTVar changed >>= check) `orElse` (readTVar backstop >>= check))
        go after
  withAsync (onNetworkEvents hub.journal (atomically (writeTVar changed True))) (const (go Map.empty))
 where
  act member event = do
    for_ [at | Dialling at _ <- [event]] \at ->
      for_ keepaliveOnce (hub.wg.setEndpoint hub.config.interface member.publicKey at >=> report)
    hub.journal.write (described (fromRight member.publicKey (admissible hub.trust.policy member)) event)
  report = either (hub.journal.write . describeWgError) pure
  keepaliveOnce = [Just 0, Just 1, Just 0]
