-- | Day 01 — the most and least common container IDs.
--
-- Parse one integer ID per line and count how often each distinct ID occurs with a 'Map'.
-- Part 1 multiplies the three IDs with the highest counts; part 2 multiplies the three with the
-- lowest. Both sort the distinct IDs by count, so the work is O(n log n) for the n input lines
-- plus O(k log k) for the k distinct IDs, with O(k) extra space.
module Aoc.Days.Day01
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines', readInteger)
import Data.Function (on)
import Data.List (sortBy)
import qualified Data.Map.Strict as Map
import Data.Maybe (mapMaybe)
import Data.Text (Text)

day :: Day
day = Day {dayNumber = 1, dayPart1 = part1, dayPart2 = part2}

-- | Multiply the three most frequent IDs.
part1 :: Text -> Answer
part1 = show . productOf . take 3 . sortBy (flip compare `on` snd) . frequencies

-- | Multiply the three least frequent IDs.
part2 :: Text -> Answer
part2 = show . productOf . take 3 . sortBy (compare `on` snd) . frequencies

-- | Distinct IDs paired with their occurrence counts, in ascending ID order.
frequencies :: Text -> [(Integer, Integer)]
frequencies =
  Map.toList
    . Map.fromListWith (+)
    . map (\ident -> (ident, 1 :: Integer))
    . mapMaybe readInteger
    . lines'

-- | Multiply the IDs in a frequency table. Empty input yields the empty product, @1@.
productOf :: [(Integer, Integer)] -> Integer
productOf = product . map fst
