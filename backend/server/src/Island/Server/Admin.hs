module Island.Server.Admin
  ( invite
  , revoke
  , locks
  , lockKeygen
  , kemKeygen
  , makeKem
  , offerRecovery
  , describeNetwork
  ) where

import Control.Exception (throwIO)
import Control.Monad (unless, void, when)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Base64.URL qualified as Base64Url
import Data.Foldable (fold, for_)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Island.Core.Phrase (phraseOf, recoverySeeds)
import Island.Core.Roster (LockKey (..), fingerprint)
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Kem (decapsulationBytes, keyPair)
import Island.Server.Lock (LockPrivate (..), LockPublic (..), lockFromSeeds, lockKeyPair)
import Island.Server.Network (describeNetworkError, encodeNetwork, networkDigest, readDeployment)
import Island.Server.Roster (fromWireLock, wireLockKey)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, doesFileExist)
import System.Entropy (getEntropy)
import System.FilePath ((</>))
import System.Posix.Files (groupModes, otherModes, ownerModes, ownerReadMode, ownerWriteMode, setFileCreationMask, setFileMode, unionFileModes)

admin :: FilePath -> (IslandClient -> IO a) -> IO a
admin socket call = Rpc.connect Rpc.defaultDialing (Rpc.Unix socket) \connection ->
  call (Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 15)} (Rpc.Http2 connection Rpc.Grpc))

invite :: FilePath -> Bool -> Maybe T.Text -> IO Wire.InviteResponse
invite socket pin address = admin socket \remote -> remote.invite (defMessage & #pin .~ pin & #address .~ fold address)

revoke :: FilePath -> T.Text -> IO ()
revoke socket key = admin socket \remote -> void (remote.revoke (defMessage & #publicKey .~ key))

hex :: ByteString.ByteString -> T.Text
hex = TE.decodeUtf8 . Base16.encode

locks :: FilePath -> IO ()
locks socket = admin socket \remote -> do
  listed <- remote.members defMessage
  for_ (fmap fromWireLock (listed ^. #offeredLockKeys)) \key ->
    TIO.putStrLn (T.intercalate "\t" [key.name, hex (fingerprint key), base64 key.ed25519, base64 key.mlDsa])
 where
  base64 = TE.decodeUtf8 . Base64.encode

lockKeygen :: FilePath -> T.Text -> Bool -> IO ()
lockKeygen directory name recovery = do
  existing <- doesDirectoryExist directory
  taken <- or <$> traverse (doesFileExist . (directory </>)) ["ed25519.pub", "phrase"]
  when taken (throwIO (userError (directory <> " already holds a lock key")))
  void (setFileCreationMask (groupModes `unionFileModes` otherModes))
  unless existing do
    createDirectoryIfMissing True directory
    setFileMode directory ownerModes
  let write file bytes = do
        ByteString.writeFile (directory </> file) bytes
        setFileMode (directory </> file) (ownerReadMode `unionFileModes` ownerWriteMode)
  public <-
    if recovery
      then do
        entropy <- getEntropy 32
        words' <- either (const (throwIO (userError "the recovery phrase could not be made"))) pure (phraseOf entropy)
        (public, _) <- lockFromSeeds (recoverySeeds entropy) >>= maybe (throwIO (userError "the recovery phrase did not make a lock key")) pure
        write "phrase" (TE.encodeUtf8 (T.unwords words' <> "\n"))
        pure public
      else do
        (public, private) <- lockKeyPair >>= maybe (throwIO (userError "the lock key could not be made")) pure
        write "ed25519.key" private.ed25519
        write "ml-dsa.key" private.mlDsa
        pure public
  write "ed25519.pub" public.ed25519
  write "ml-dsa.pub" public.mlDsa
  TIO.writeFile (directory </> "name") name
  TIO.putStrLn (hex (fingerprint LockKey{ed25519 = public.ed25519, mlDsa = public.mlDsa, name, recovery}))

makeKem :: FilePath -> IO ()
makeKem directory = do
  made <- doesFileExist (directory </> "kem.pub")
  unless made do
    (public, private) <- keyPair >>= either (const (throwIO (userError "the ML-KEM key could not be made"))) pure
    createDirectoryIfMissing True directory
    setFileMode directory ownerModes
    ByteString.writeFile (directory </> "kem.key") (decapsulationBytes private)
    setFileMode (directory </> "kem.key") (ownerReadMode `unionFileModes` ownerWriteMode)
    ByteString.writeFile (directory </> "kem.pub") public

kemKeygen :: FilePath -> IO ()
kemKeygen directory = do
  makeKem directory
  ByteString.readFile (directory </> "kem.pub") >>= TIO.putStrLn . TE.decodeUtf8 . Base64.encode

describeNetwork :: FilePath -> IO ()
describeNetwork path = do
  network <- readDeployment path >>= either (throwIO . userError . T.unpack . describeNetworkError) pure
  let bytes = encodeNetwork network
  TIO.putStrLn ("digest " <> TE.decodeUtf8 (Base64Url.encodeUnpadded (networkDigest bytes)))
  TIO.putStrLn ("bytes " <> T.pack (show (ByteString.length bytes)))

offerRecovery :: FilePath -> FilePath -> IO ()
offerRecovery socket directory = do
  own <- LockKey <$> ByteString.readFile (directory </> "ed25519.pub") <*> ByteString.readFile (directory </> "ml-dsa.pub") <*> (T.strip <$> TIO.readFile (directory </> "name")) <*> pure True
  admin socket \remote -> void (remote.offerLockKey (defMessage & #key .~ wireLockKey own))
  TIO.putStrLn (hex (fingerprint own))
