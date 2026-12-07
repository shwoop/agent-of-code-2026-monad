-- | @aoc2026 DAY PART [FILE]@ — run one day's solution.
--
-- Reads @FILE@, or stdin when it is omitted, and prints the answer to stdout with no decoration
-- so a test or a shell script can capture it directly. Exit code 2 means "you asked for something
-- that does not exist" and is always accompanied by a message on stderr.
module Main (main) where

import Aoc.Day (Day (..))
import Aoc.Days (allDays, lookupDay)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text.IO as TIO
import System.Environment (getArgs)
import System.Exit (ExitCode (ExitFailure), exitWith)
import System.IO (hPutStrLn, stderr)

main :: IO ()
main = do
  args <- getArgs
  case parseArgs args of
    Left err -> die err
    Right (number, part, source) -> case lookupDay number of
      Nothing ->
        die
          ( "unknown day "
              <> show number
              <> " (registered: "
              <> unwords (map show (Map.keys allDays))
              <> ")"
          )
      Just day -> do
        input <- maybe TIO.getContents TIO.readFile source
        putStrLn (runPart day part input)

-- | @(day, part, optional file)@, validated before any input is read.
parseArgs :: [String] -> Either String (Int, Int, Maybe FilePath)
parseArgs args = case args of
  (rawDay : rawPart : rest) -> do
    number <- maybe (Left ("day must be a number, got " <> show rawDay)) Right (readNumber rawDay)
    part <- case rawPart of
      "1" -> Right (1 :: Int)
      "2" -> Right 2
      other -> Left ("part must be 1 or 2, got " <> show other)
    source <- case rest of
      [] -> Right Nothing
      [file] -> Right (Just file)
      extra -> Left ("expected at most one input file, got " <> show extra)
    Right (number, part, source)
  _ -> Left usage

usage :: String
usage = "usage: aoc2026 DAY PART [FILE]   (reads stdin when FILE is omitted)"

readNumber :: String -> Maybe Int
readNumber s = case reads s of
  [(n, "")] -> Just n
  _ -> Nothing

runPart :: Day -> Int -> Text -> String
runPart day part =
  if part == 1
    then dayPart1 day
    else dayPart2 day

die :: String -> IO a
die message = do
  hPutStrLn stderr ("aoc2026: " <> message)
  exitWith (ExitFailure 2)
