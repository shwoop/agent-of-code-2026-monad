-- | Day 02 — total distance travelled along repeating colored waypoints.
--
-- Waypoints cycle through @roygbv@, so a color is a position modulo 6 and the robot starts at red
-- (position 0). Each instruction moves to the next occurrence of its color by
-- @((target - current - 1) \`mod\` 6) + 1@ steps, after which the current color is the target.
-- A single left fold over the program sums those steps.
-- Part 1 is @O(n)@ time in the program length and @O(1)@ extra space; part 2 is not implemented.
module Aoc.Days.Day02
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Data.Text (Text)
import qualified Data.Text as T

day :: Day
day = Day {dayNumber = 2, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 = show . snd . T.foldl' step (0, 0)

part2 :: Text -> Answer
part2 _input = "TODO"

-- | Carry the current waypoint position and the distance travelled so far.
step :: (Integer, Integer) -> Char -> (Integer, Integer)
step (current, distance) colour = case colourIndex colour of
  Nothing -> (current, distance)
  Just target -> (target, distance + ((target - current - 1) `mod` 6) + 1)

colourIndex :: Char -> Maybe Integer
colourIndex colour = case colour of
  'r' -> Just 0
  'o' -> Just 1
  'y' -> Just 2
  'g' -> Just 3
  'b' -> Just 4
  'v' -> Just 5
  _ -> Nothing
