-- | Day 01 — the three most and least common container IDs.
--
-- Count the occurrences of every ID with a 'Map', then sort the @(count, id)@ pairs by count.
-- Part 1 multiplies the IDs of the three highest counts; part 2 the three lowest.
-- Both are @O(n log n)@ in the number of input lines (the sort dominates the @O(n)@ counting).
module Aoc.Days.Day01
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines', readInteger)
import Data.List (sortOn)
import qualified Data.Map.Strict as Map
import Data.Maybe (mapMaybe)
import Data.Text (Text)

day :: Day
day = Day {dayNumber = 1, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 = show . product . map snd . take 3 . reverse . ranked

part2 :: Text -> Answer
part2 = show . product . map snd . take 3 . ranked

-- | @(count, id)@ pairs sorted by ascending count, with the ID breaking ties.
ranked :: Text -> [(Integer, Integer)]
ranked input =
  sortOn id
    [ (count, value)
    | (value, count) <- Map.toList (counts input)
    ]

counts :: Text -> Map.Map Integer Integer
counts = Map.fromListWith (+) . map (\value -> (value, 1)) . mapMaybe readInteger . lines'
