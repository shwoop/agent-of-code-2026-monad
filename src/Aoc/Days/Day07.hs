-- | Day 07: Lava Flows.
--
-- Parse each instruction as a location that is either a constant, an offset from another
-- location, or the midpoint of two others. Repeatedly resolve every instruction whose
-- dependencies are already known until no new location can be found, then read SHOVEL.
-- With N named locations and R instructions, worst-case time is O(NR) and space is O(N + R).
module Aoc.Days.Day07
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines', readInteger)
import qualified Data.Map.Strict as Map
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import qualified Data.Text as T

day :: Day
day = Day {dayNumber = 7, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 input = case Map.lookup "SHOVEL" (solve (parseInput input)) of
  Just (x, y) -> show x <> "," <> show y
  Nothing -> ""

part2 :: Text -> Answer
part2 _input = "TODO"

type Point = (Integer, Integer)

data Instruction
  = At Point
  | Relative Point Text
  | Between Text Text

-- | All well-formed instructions in the input, dropping unrecognised lines.
parseInput :: Text -> [(Text, Instruction)]
parseInput = mapMaybe parseInstruction . lines'

parseInstruction :: Text -> Maybe (Text, Instruction)
parseInstruction line = case T.words line of
  (name : "is" : "at" : coord : _) -> do
    point <- parsePair coord
    pure (name, At point)
  (name : "is" : offset : "from" : base : _) -> do
    delta <- parsePair offset
    pure (name, Relative delta base)
  (name : "is" : "between" : left : "and" : right : _) ->
    pure (name, Between left right)
  _ -> Nothing

parsePair :: Text -> Maybe Point
parsePair raw = case T.splitOn "," raw of
  [xText, yText] -> do
    x <- parseSigned xText
    y <- parseSigned yText
    pure (x, y)
  _ -> Nothing

-- | Parse an integer, accepting an explicit leading @+@ which 'readInteger' rejects.
parseSigned :: Text -> Maybe Integer
parseSigned raw = case T.uncons (T.strip raw) of
  Just ('+', rest) -> readInteger rest
  _ -> readInteger raw

-- | Propagate known locations until no further instruction can be applied.
solve :: [(Text, Instruction)] -> Map.Map Text Point
solve instructions = propagate Map.empty instructions

propagate :: Map.Map Text Point -> [(Text, Instruction)] -> Map.Map Text Point
propagate known instructions =
  let (known', changed) = foldl' step (known, False) instructions
  in if changed then propagate known' instructions else known'
  where
    step (acc, changed) (name, instruction) =
      case resolve acc instruction of
        Nothing -> (acc, changed)
        Just point -> case Map.lookup name acc of
          Nothing -> (Map.insert name point acc, True)
          Just existing
            | existing == point -> (acc, changed)
            | otherwise -> (acc, changed)

-- | Coordinate described by an instruction, if all of its dependencies are known.
resolve :: Map.Map Text Point -> Instruction -> Maybe Point
resolve known instruction = case instruction of
  At point -> Just point
  Relative (dx, dy) base -> do
    (x, y) <- Map.lookup base known
    pure (x + dx, y + dy)
  Between left right -> do
    (x1, y1) <- Map.lookup left known
    (x2, y2) <- Map.lookup right known
    pure ((x1 + x2) `div` 2, (y1 + y2) `div` 2)
