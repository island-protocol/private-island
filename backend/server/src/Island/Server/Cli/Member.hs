module Island.Server.Cli.Member
  ( main
  ) where

import Data.Aeson (encode)
import Data.ByteString.Lazy.Char8 qualified as Lazy
import Data.Text qualified as T
import Island.Server.Admin (lockKeygen)
import Island.Server.Cli.Ssh (Ssh, runSsh, sshParser)
import Island.Server.Cli.Tunneld (Tunneld, runTunneldCommand, tunneldParser)
import Island.Server.Env (stderrJournal)
import Island.Server.Join (Joining (..), Reach (..), join)
import Island.Server.Machine (Serving (..), serveMachine)
import Island.Server.Member (Flags (..), Following (..), Pins (..), follow)
import Island.Server.NetworkChange (NetworkChange (..), Step (..), networkChange)
import Island.Server.Offline (Change (..), Offline (..), offline, signerOption)
import Options.Applicative

data Command
  = Join Joining
  | Follow Following
  | Take Serving
  | Signing Offline
  | Changing NetworkChange
  | LockKeygen FilePath T.Text Bool
  | Helper Tunneld
  | Certified Ssh

main :: IO ()
main = execParser (info (commands <**> helper) (progDesc "island: join the island, follow its hub, sign its roster, and serve the desktop app")) >>= run

commands :: Parser Command
commands =
  hsubparser
    ( command "join" (info joining (progDesc "Enrol this machine and print its membership as JSON"))
        <> command "follow" (info following (progDesc "Move the hub peer to wherever the coordinator says it is"))
        <> command "machine" (info (Take <$> machine) (progDesc "Take part in direct links as a machine the host configures: pair with members that ask, report this machine's local addresses to the hub, and keep every neighbour reachable through the hub"))
        <> command "roster" (info (Signing <$> signing) (progDesc "Read the roster from the hub, verified from the pinned lock keys, and sign a change to it offline"))
        <> command "network" (info (Changing <$> changing) (progDesc "Read the roster from the hub, verified from the pinned lock keys, and propose or approve a new network descriptor, which takes effect once two trusted lock keys or the recovery key sign it"))
        <> command "lock-keygen" (info (LockKeygen <$> strOption (long "out") <*> strOption (long "name") <*> switch (long "recovery" <> help "Make a recovery key instead: its 24 words go to the file phrase, and no private key is written")) (progDesc "Make a lock key in a directory and print its fingerprint"))
        <> command "tunneld" (info (Helper <$> tunneldParser) (progDesc "The desktop app's root helper: its tunnel, keys and lock key"))
        <> command "ssh" (info (Certified <$> sshParser) (progDesc "SSH by island identity: certificates from the hub's authority, and the principals files sshd reads"))
    )
 where
  secret = Left <$> strOption (long "code") <|> Right <$> strOption (long "pin")
  joining =
    fmap Join $
      Joining
        <$> ( Invited
                <$> (strOption (long "invite" <> help "The invitation as text, as an app or `island-coordinator invite` shows it") <|> strArgument (metavar "INVITATION" <> help "The invitation as text, the same as --invite"))
                  <|> Pinned
                <$> strOption (long "host")
                <*> option auto (long "port")
                <*> strOption (long "edge-kem")
                <*> secret
                  <|> Known
                <$> secret
            )
        <*> strOption (long "name")
        <*> strOption (long "public-key")
        <*> optional (strOption (long "network" <> help "The network file: written after a join with --invite, read for --code or --pin without --host"))
  signing =
    Offline
      <$> strOption (long "trust" <> help "The trust file: pinned lock keys, recovery key, floor, pool, reserved keys and addresses, the hub's address")
      <*> some signerOption
      <*> hsubparser
        ( command "show" (info (pure Show) (progDesc "Show the verified roster"))
            <> command "approve" (info (Approve <$> strOption (long "public-key") <*> strOption (long "name") <*> strOption (long "address")) (progDesc "Admit a device"))
            <> command "remove" (info (Remove <$> strOption (long "public-key")) (progDesc "Remove a member"))
            <> command "trust-lock" (info (TrustLock <$> strOption (long "key") <*> switch (long "recovery")) (progDesc "Trust a lock key from its directory of public halves"))
            <> command "untrust-lock" (info (UntrustLock <$> strOption (long "fingerprint")) (progDesc "Stop trusting a lock key"))
            <> command "rename" (info (Rename <$> strOption (long "public-key") <*> strOption (long "name")) (progDesc "Rename a member, and the lock key that carries its name"))
        )
  changing =
    NetworkChange
      <$> strOption (long "trust" <> help "The trust file, as for `island roster`")
      <*> many signerOption
      <*> optional (strOption (long "from" <> help "The descriptor in force, when the hub's history does not carry it: the one the island started from"))
      <*> optional (strOption (long "out" <> help "Where to save a change signed once, for a second lock key to approve"))
      <*> hsubparser
        ( command "show" (info (pure Showing) (progDesc "Show which network descriptor the verified roster names"))
            <> command "propose" (info (Proposing <$> strOption (long "network" <> help "The new descriptor, in the app's deployment.json form or as `island join` saves it")) (progDesc "Sign a roster naming a new descriptor, built on the one in force"))
            <> command "approve" (info (Approving <$> strOption (long "proposal" <> help "A change signed once, as `propose --out` saved it")) (progDesc "Countersign a proposed descriptor"))
        )
  machine =
    Serving
      <$> strOption (long "network" <> help "The network descriptor, as `island join --invite` saves it or in the app's deployment.json form")
      <*> strOption (long "interface" <> help "The machine's own WireGuard interface, set up by the host")
      <*> many (strOption (long "keep" <> help "A peer the host configures, which is never removed; the hub, the edge and the network's machines always are kept"))
      <*> many (strOption (long "limited" <> help "The island address of a limited member, which pairs only with the hub: never a neighbour here, and its pair offers are refused"))
  following =
    fmap Follow $
      Following
        <$> ( Described
                <$> strOption (long "network" <> help "The network file `island join --invite` wrote")
                  <|> fmap Given (Flags <$> strOption (long "host") <*> option auto (long "port") <*> strOption (long "hub-key") <*> strOption (long "edge-key") <*> strOption (long "hub-signing") <*> strOption (long "trust"))
            )
        <*> strOption (long "interface")
        <*> strOption (long "edge-base")
        <*> option auto (long "rotate-every" <> value 120)

run :: Command -> IO ()
run = \case
  Join joining -> join joining >>= Lazy.putStrLn . encode
  Follow following -> follow stderrJournal following
  Take serving -> serveMachine stderrJournal serving
  Signing request -> offline request
  Changing request -> networkChange request
  LockKeygen directory name recovery -> lockKeygen directory name recovery
  Helper daemon -> runTunneldCommand daemon
  Certified ssh -> runSsh ssh
