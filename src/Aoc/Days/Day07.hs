-- | Day 07 — line count and numeric sum.
--
-- The input is one value per line: read it with "Aoc.Input" helpers and walk it twice.
-- 'part1' counts the non-empty lines; 'part2' sums every integer appearing in the text.
-- Both are total: empty or garbage input yields @0@ rather than an exception.
-- Each part is a single pass over the input, O(n) time in its length and O(1) extra space
-- (the sum is accumulated strictly, the line list is consumed lazily).
module Aoc.Days.Day07
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (digits, lines')
import Data.Text (Text)

day :: Day
day = Day {dayNumber = 7, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 = show . length . lines'

part2 :: Text -> Answer
part2 = show . sum . digits
