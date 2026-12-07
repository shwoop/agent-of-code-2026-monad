-- | Day 07 — line counting and digit summation.
--
-- Part 1 counts the non-empty lines of the input; part 2 sums every integer the input contains.
-- Both parts make a single pass over the text (O(n) in characters) and use 'Integer' throughout,
-- so an empty input yields 0 for each part. Parsing is delegated to "Aoc.Input", which keeps both
-- functions total: no line is ever read with 'head', '!!', 'fromJust', or 'read'.
module Aoc.Days.Day07
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (digits, lines')
import Data.Text (Text)

day :: Day
day = Day {dayNumber = 7, dayPart1 = part1, dayPart2 = part2}

-- 'lines'' drops blank lines, so only non-empty lines are counted.
part1 :: Text -> Answer
part1 = show . length . lines'

-- 'digits' extracts every integer, including negatives, and they are all summed.
part2 :: Text -> Answer
part2 = show . sum . digits
