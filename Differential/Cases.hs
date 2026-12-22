-- Random inputs with the Haskell core's answers, as JSON for Compare.kelp: Cases <seed> <count>
module Main (main) where

import Data.Aeson (Value, encode, object, (.=))
import Data.Bits (shiftR, xor)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Lazy.Char8 qualified as Lazy
import Data.List (mapAccumL)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)
import Island.Core.Candidate
import Island.Core.Dump (Endpoint (..), PeerState (..), renderEndpoint)
import Island.Core.Mesh (label)
import Island.Core.Principals
import Island.Core.Sampler (Transition (..), sample)
import Island.Core.WireGuard (Allowed, renderIp)
import System.Environment (getArgs)

type Random a = Word64 -> (Word64, a)

next :: Word64 -> Word64
next s0 = s3 where { s1 = s0 `xor` (s0 * 8192); s2 = s1 `xor` (s1 `shiftR` 7); s3 = s2 `xor` (s2 * 131072) }

below :: Int -> Random Int
below n s = let s' = next s in (s', fromIntegral ((s' `shiftR` 11) `mod` fromIntegral n))

pick :: [a] -> Random a
pick xs s = let (s', i) = below (length xs) s in (s', xs !! i)

listOf :: Int -> Random a -> Random [a]
listOf most one s = let (s', n) = below (most + 1) s in mapAccumL (\t _ -> one t) s' [1 .. n]

maybeOf :: Random a -> Random (Maybe a)
maybeOf one s = case below 3 s of { (s', 0) -> (s', Nothing); (s', _) -> Just <$> one s' }

textOf :: Int -> String -> Random T.Text
textOf most from s = T.pack <$> listOf most (pick from) s

hosts :: [T.Text]
hosts = ["192.168.1.1", "192.168.1.23", "192.168.1.40", "192.168.2.9", "10.9.9.9", "10.20.0.7", "172.16.0.9", "172.32.0.9", "169.254.7.7", "203.0.113.4", "198.51.100.7", "127.0.0.1", "fd00::23", "fd00::40", "fd00:0:0:1::2", "2001:db8::7", "fe80::1", "::1"]

endpoint :: Random Endpoint
endpoint s = let { (s1, host) = pick hosts s; (s2, port) = pick [0, 1, 51820, 51841] s1 } in (s2, Endpoint{host, port})

cases :: Int -> Random Value -> Random [Value]
cases count one s = mapAccumL (\t _ -> one t) s [1 .. count]

labels, addresses, kept, ladders, stories, accesses :: Random Value
labels s = let (s', name) = textOf 64 "abzAZ019 -_'.~!" s in (s', object ["name" .= name, "label" .= label name])
addresses s0 = let { (s, made) = textOf 12 "0123456789abcdf.::" s0; (s', text) = pick (made : hosts) s } in (s', object ["text" .= text, "ip" .= (parseIp text >>= \ip -> if renderIp ip == text then Just text else Nothing)])
kept s = let (s', offered) = listOf 14 endpoint s in (s', object ["offered" .= fmap renderEndpoint offered, "accepted" .= fmap renderEndpoint (accepted island offered)])
ladders s =
  let (s1, own) = listOf 3 (pick hosts) s
      (s2, seen) = maybeOf endpoint s1
      (s3, reported) = listOf 5 endpoint s2
      found = ladderOf (mapMaybe parseIp own) seen reported
   in (s3, object ["own" .= own, "seen" .= fmap renderEndpoint seen, "reported" .= fmap renderEndpoint reported, "rungs" .= foldMap (fmap renderEndpoint . (.tries)) found, "rest" .= fmap (renderEndpoint . (.rest)) found])
accesses s =
  let (s1, principal) = textOf 6 "ab9.@-_ #," s
      (s2, command) = maybeOf (textOf 8 "ab \\\"',\t;") s1
      (s3, from) = maybeOf (listOf 3 (textOf 5 "10.*?!:/\",")) s2
      line = either (const Nothing) Just (renderAccess Access{principal, command, from})
   in (s3, object ["access" .= object ["principal" .= principal, "command" .= command, "from" .= from], "line" .= line])
stories s0 =
  let (s1, readings) = listOf 12 reading s0
      reading s = let { (sa, pause) = pick [1, 5, 60, 179, 180, 200] s; (sb, peers) = mapAccumL peer sa [1 .. 3 :: Int] } in (sb, (toInteger (pause :: Int), concat peers))
      peer s number = case below 5 s of
        (s', 0) -> (s', [])
        (s', _) -> let { (sa, at) = maybeOf endpoint s'; (sb, ago) = pick [0, 0, 1, 100, 179, 180, 400] sa } in (sb, [(keyOf number, at, toInteger (ago :: Int))])
      timed = drop 1 (scanl (\(at, _) (pause, peers) -> (at + pause, peers)) (100000, []) readings)
      states = [(at, [PeerState{publicKey, endpoint = where', latestHandshake = if ago == 0 then 0 else at - ago} | (publicKey, where', ago) <- peers]) | (at, peers) <- timed]
      told = snd (mapAccumL (\links (at, peers) -> sample at peers links) Map.empty states)
   in (s1, object ["readings" .= [object ["at" .= at, "peers" .= [object ["key" .= p.publicKey, "endpoint" .= fmap renderEndpoint p.endpoint, "handshake" .= p.latestHandshake] | p <- peers]] | (at, peers) <- states], "told" .= fmap (fmap said) told])
 where
  keyOf number = TE.decodeUtf8 (Base64.encode (ByteString.replicate 32 (fromIntegral number)))
  said = \case
    Moved key at -> "moved " <> key <> " " <> renderEndpoint at
    Handshook key at -> "handshook " <> key <> " " <> T.pack (show at)
    Alive key -> "alive " <> key
    Silent key -> "silent " <> key
    Forgotten key -> "forgotten " <> key

island :: Allowed
island = islandWith "10.20.0.0" 24

main :: IO ()
main = do
  [seed, count] <- fmap read <$> getArgs
  let run s one = cases count one s
      (s1, a) = run (fromIntegral (seed :: Int) + 88172645463325252) labels
      (s2, b) = run s1 addresses
      (s3, c) = run s2 kept
      (s4, d) = run s3 ladders
      (s5, e) = run s4 stories
      (_, f) = run s5 accesses
  Lazy.putStrLn (encode (object ["labels" .= a, "addresses" .= b, "candidates" .= c, "ladders" .= d, "stories" .= e, "accesses" .= f]))
