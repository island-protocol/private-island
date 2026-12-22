module Main (main) where

import Candidates (candidateTests)
import Descriptor (networkTests)
import Dial (dialTests)
import Drained (drainTests)
import Hedgehog (checkParallel, checkSequential)
import Hedgehog.Main (defaultMain)
import Server (serverTests)
import Watching (watchingTests)

main :: IO ()
main = defaultMain ((checkParallel <$> [serverTests, networkTests, candidateTests, dialTests, drainTests]) <> [checkSequential watchingTests])
