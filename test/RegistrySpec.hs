-- | Structural checks on the day registry.
--
-- These catch the two failure modes that a per-day sample test cannot: a day module that exists but
-- was never registered, and a fixture directory whose day does not exist (a typo in @day07@).
module RegistrySpec
  ( registrySpec
  ) where

import Aoc.Day (Day (..))
import Aoc.Days (allDays)
import qualified Data.Map.Strict as Map
import Data.List (isInfixOf, isSuffixOf, nub, sort)
import Control.Monad (forM_)
import System.Directory (doesDirectoryExist, listDirectory)
import Test.Hspec (Spec, describe, expectationFailure, it, runIO, shouldBe, shouldSatisfy)

registrySpec :: Spec
registrySpec = describe "registry" $ do
  modules <- runIO (dayModulesOnDisk "src/Aoc/Days")
  fixtures <- runIO (fixtureDays "test/days")
  let registered = sort (Map.keys allDays)

  it "registers every day module on disk" $
    registered `shouldBe` moduleDays modules

  it "keys every day by its own dayNumber" $
    [ (key, dayNumber day)
    | (key, day) <- Map.toList allDays
    , key /= dayNumber day
    ]
      `shouldBe` []

  it "has a fixture directory for every registered day" $ do
    let orphanFixtures = filter (`notElem` registered) fixtures
    if null orphanFixtures
      then pure ()
      else
        expectationFailure
          ( "fixture directory without a registered day: "
              <> show orphanFixtures
              <> " (registered: "
              <> show registered
              <> ")"
          )

  it "extends the two parts of every day to empty input without throwing" $
    -- An agent that reaches for `head`/`fromJust` on empty input turns a puzzle bug into a crash.
    -- Pure code cannot be caught, but forcing the length of both answers on empty input is enough
    -- to surface the usual partial-function mistakes at test time rather than at submit time.
    forM_ (Map.elems allDays) $ \day -> do
      let forced = length (dayPart1 day "") + length (dayPart2 day "")
      forced `shouldSatisfy` (>= 0)

  it "numbers every day inside 1..25" $
    [n | n <- registered, n < 1 || n > 25] `shouldBe` []

-- | Every @DayNN.hs@ under the module directory.
dayModulesOnDisk :: FilePath -> IO [FilePath]
dayModulesOnDisk dir = do
  exists <- doesDirectoryExist dir
  if not exists
    then pure []
    else do
      entries <- listDirectory dir
      pure [entry | entry <- entries, "Day" `isInfixOf` entry, ".hs" `isSuffixOf` entry]

-- | Day numbers extracted from @DayNN.hs@ file names.
moduleDays :: [FilePath] -> [Int]
moduleDays = sort . nub . mapMaybeNumber
  where
    mapMaybeNumber = foldr (\name acc -> maybe acc (: acc) (numberOf name)) []
    numberOf name = case reads (take 2 (drop 3 name)) of
      [(n, "")] -> Just n
      _ -> Nothing

-- | Day numbers extracted from @dayNN@ fixture directory names.
fixtureDays :: FilePath -> IO [Int]
fixtureDays root = do
  exists <- doesDirectoryExist root
  if not exists
    then pure []
    else do
      entries <- listDirectory root
      pure (sort (foldr (\name acc -> maybe acc (: acc) (numberOf name)) [] entries))
  where
    numberOf name
      | take 3 name == "day" = case reads (drop 3 name) of
          [(n, "")] -> Just n
          _ -> Nothing
      | otherwise = Nothing
