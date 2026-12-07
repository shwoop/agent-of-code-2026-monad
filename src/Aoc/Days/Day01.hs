-- | Day 01 — placeholder day.
--
-- The first day in the repo is deliberately fake so the harness can be exercised end to end
-- before any real puzzle text is committed. Replace it when day 1 of the real puzzle lands:
-- keep the shape, change the numbers.
module Aoc.Days.Day01
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (digits, lines')
import Data.Text (Text)

day :: Day
day = Day {dayNumber = 1, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 = show . length . lines'

part2 :: Text -> Answer
part2 = show . sum . digits
