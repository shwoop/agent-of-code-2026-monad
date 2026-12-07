-- | Day 01 — find the IDs whose containers are most or least common.
--
-- Parse one ID per line, tally occurrences in a 'Map', then sort the distinct IDs by
-- @(count, id)@: part 1 takes the three highest counts, part 2 the three lowest, and
-- multiplies the chosen IDs together. Ties fall back to the numeric ID so the result is
-- deterministic. Counting is @O(n log d)@ and sorting is @O(d log d)@ for @d@ distinct IDs.
module Aoc.Days.Day01
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines', readInteger)
import Data.List (sortOn)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import qualified Data.Map.Strict as Map

day :: Day
day = Day {dayNumber = 1, dayPart1 = part1, dayPart2 = part2}

-- | Product of the three most frequent IDs.
part1 :: Text -> Answer
part1 = answerFor mostCommon

-- | Product of the three least frequent IDs.
part2 :: Text -> Answer
part2 = answerFor leastCommon

answerFor :: (Text -> [Integer]) -> Text -> Answer
answerFor pick = show . product . take 3 . pick

mostCommon :: Text -> [Integer]
mostCommon = map fst . sortOn (\(ident, count) -> (negate count, ident)) . frequencies

leastCommon :: Text -> [Integer]
leastCommon = map fst . sortOn (\(ident, count) -> (count, ident)) . frequencies

frequencies :: Text -> [(Integer, Integer)]
frequencies = Map.toList . Map.fromListWith (+) . map (\ident -> (ident, 1)) . parseIds

parseIds :: Text -> [Integer]
parseIds = mapMaybe readInteger . lines'
