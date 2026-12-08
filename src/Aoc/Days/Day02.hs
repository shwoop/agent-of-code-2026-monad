-- | Day 02 — total distance travelled along repeating colored waypoints.
--
-- Waypoints cycle through @roygbv@, so colors are positions modulo 6 and the robot starts at red.
-- Part 1 follows each instruction to the next occurrence of its color and sums the @O(1)@ moves.
-- Part 2 greedily consumes the farthest available color (6 down to 1) and simulates the result.
-- Both parts are @O(n)@ time in the program length and @O(1)@ extra space beyond the six counts.
module Aoc.Days.Day02
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Data.Text (Text)
import qualified Data.Map.Strict as Map
import qualified Data.Text as T

day :: Day
day = Day {dayNumber = 2, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 = show . snd . T.foldl' step (0, 0)

part2 :: Text -> Answer
part2 input = show (simulate 0 0 (colours input))

-- | Carry the current waypoint position and the distance travelled so far.
step :: (Integer, Integer) -> Char -> (Integer, Integer)
step (current, distance) colour = case colourIndex colour of
  Nothing -> (current, distance)
  Just target -> (target, distance + ((target - current - 1) `mod` 6) + 1)

-- | Count the remaining instructions of each color, ignoring anything else.
colours :: Text -> Map.Map Integer Integer
colours = T.foldl' add Map.empty
  where
    add counts colour = case colourIndex colour of
      Nothing -> counts
      Just index -> Map.insertWith (+) index 1 counts

-- | Follow the greedy rearrangement until no instructions remain.
simulate :: Integer -> Integer -> Map.Map Integer Integer -> Integer
simulate current distance counts = case bestMove current counts of
  Nothing -> distance
  Just (target, moved) ->
    simulate target (distance + moved) (consume target counts)

-- | The available color farthest from the current waypoint, with its distance (6 down to 1).
bestMove :: Integer -> Map.Map Integer Integer -> Maybe (Integer, Integer)
bestMove current counts = go 6
  where
    go distance
      | distance <= 0 = Nothing
      | remaining target > 0 = Just (target, distance)
      | otherwise = go (distance - 1)
      where
        target = (current + distance) `mod` 6
    remaining index = Map.findWithDefault 0 index counts

-- | Remove one instruction of the given color.
consume :: Integer -> Map.Map Integer Integer -> Map.Map Integer Integer
consume index =
  Map.update
    (\remaining -> if remaining <= 1 then Nothing else Just (remaining - 1))
    index

colourIndex :: Char -> Maybe Integer
colourIndex colour = case colour of
  'r' -> Just 0
  'o' -> Just 1
  'y' -> Just 2
  'g' -> Just 3
  'b' -> Just 4
  'v' -> Just 5
  _ -> Nothing
