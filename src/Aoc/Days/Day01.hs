-- | Day 01 — most common IDs.
--
-- Parse each non-empty line as an 'Integer', tally occurrences in a 'Map', then sort the
-- @(ID, count)@ pairs by descending count and multiply the IDs of the first three.
-- Ties need no special treatment: any order still selects three IDs with maximal counts.
-- Part 1 runs in @O(n log n)@ time (from the sort) and @O(n)@ space; part 2 is not published.
module Aoc.Days.Day01
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines', readInteger)
import Data.List (sortOn)
import qualified Data.Map.Strict as Map
import Data.Maybe (mapMaybe)
import Data.Ord (Down (..))
import Data.Text (Text)

day :: Day
day = Day {dayNumber = 1, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 input = case ids of
  [] -> "0"
  _ -> show (product (take 3 (map fst top)))
  where
    ids = mapMaybe readInteger (lines' input)
    counts = Map.toList (Map.fromListWith (+) [(n, 1 :: Integer) | n <- ids])
    top = sortOn (Down . snd) counts

part2 :: Text -> Answer
part2 = const "TODO"