-- | Sample-driven test suite.
--
-- Every directory under @test/days/@ is a day. Its @sample.txt@ is the example input from the
-- puzzle and @expected.txt@ holds @PART: ANSWER@ lines. Nothing here is written per day: adding
-- a directory is enough, which is the point — an agent gets a red test for free.
module Main (main) where

import Aoc.Day (Answer, Day (..))
import Aoc.Days (lookupDay)
import Control.Monad (forM_, unless)
import Data.Char (isDigit)
import qualified Data.Text as T
import qualified Data.Text.IO as TIO
import RegistrySpec (registrySpec)
import System.Directory (doesDirectoryExist, doesFileExist, listDirectory)
import System.FilePath ((</>))
import Test.Hspec
  ( SpecWith
  , describe
  , expectationFailure
  , hspec
  , it
  , runIO
  , shouldBe
  )

daysRoot :: FilePath
daysRoot = "test/days"

main :: IO ()
main = hspec $ do
  describe "samples" $ do
    dirs <- runIO (dayDirectories daysRoot)
    forM_ dirs $ \dir -> describe dir (sampleSpec dir)
  registrySpec

-- | Sorted @dayNN@ directory names under the fixture root.
dayDirectories :: FilePath -> IO [FilePath]
dayDirectories root = do
  exists <- doesDirectoryExist root
  if not exists
    then pure []
    else do
      entries <- listDirectory root
      pure (filter isDayDir entries)

isDayDir :: FilePath -> Bool
isDayDir name = take 3 name == "day" && all isDigit (drop 3 name) && length name > 3

sampleSpec :: FilePath -> SpecWith ()
sampleSpec dir = do
  let samplePath = daysRoot </> dir </> "sample.txt"
      expectedPath = daysRoot </> dir </> "expected.txt"
  present <- runIO (doesFileExist samplePath)
  unless present $
    it "has a sample.txt" $
      expectationFailure ("missing fixture: " <> samplePath)
  expected <- runIO (readExpected expectedPath)
  case expected of
    Left err ->
      it "has a readable expected.txt" $
        expectationFailure err
    Right cases ->
      case readDayNumber dir of
        Nothing ->
          it "is named dayNN" $
            expectationFailure ("directory name is not dayNN: " <> dir)
        Just number -> case lookupDay number of
          Nothing ->
            it "is a registered day" $
              expectationFailure ("day " <> show number <> " is not in Aoc.Days.all")
          Just day ->
            forM_ cases $ \(part, want) ->
              it (partLabel part <> " matches expected.txt") $ do
                input <- TIO.readFile samplePath
                runDayPart day part input `shouldBe` want

-- | @PART: ANSWER@ lines, ignoring blanks and comments.
readExpected :: FilePath -> IO (Either String [(Int, Answer)])
readExpected path = do
  exists <- doesFileExist path
  if not exists
    then pure (Left ("missing fixture: " <> path))
    else do
      contents <- TIO.readFile path
      pure (traverse parseLine (filter keep (T.lines contents)))
  where
    keep line = not (T.null (T.strip line)) && not ("#" `T.isPrefixOf` T.strip line)

parseLine :: T.Text -> Either String (Int, Answer)
parseLine line = case T.breakOn ":" (T.strip line) of
  (rawPart, rest)
    | T.null rest -> Left ("expected `PART: ANSWER`, got: " <> T.unpack line)
    | otherwise -> case reads (T.unpack (T.strip rawPart)) of
        [(part, "")] -> Right (part, T.unpack (T.strip (T.drop 1 rest)))
        _ -> Left ("part must be a number in: " <> T.unpack line)

runDayPart :: Day -> Int -> T.Text -> Answer
runDayPart day part input =
  if part == 1
    then dayPart1 day input
    else dayPart2 day input

partLabel :: Int -> String
partLabel part = "part " <> show part

readDayNumber :: FilePath -> Maybe Int
readDayNumber name = case reads (drop 3 name) of
  [(n, "")] -> Just n
  _ -> Nothing
