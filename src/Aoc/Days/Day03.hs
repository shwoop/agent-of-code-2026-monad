-- | Day 03: Foggy Forest.
--
-- Part 1 keeps tree cells in a set and probes each tree, side length, and other corners in
-- O(T * min(R,C) * log T) time and O(T) space.
-- Part 2 probes both 90-degree rotations of every unordered tree pair as a side and divides by
-- four (each square has four sides): O(T^2 * log T) time and O(T) space.
module Aoc.Days.Day03
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (grid)
import Data.Set (Set)
import qualified Data.Set as Set
import Data.Text (Text)

day :: Day
day = Day {dayNumber = 3, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 input = show (countSquares (grid input))

part2 :: Text -> Answer
part2 input = show (countAllSquares (grid input))

-- | Count every square with trees at its four corners, at any rotation.
--
-- Each unordered pair of trees can be a side, with the square on either side of the segment;
-- rotating the side vector by 90 degrees locates the two other corners in each case. Every
-- square has four sides, so each is enumerated four times and the total is divided by four.
countAllSquares :: [[Char]] -> Integer
countAllSquares rows = go (Set.toList trees) `div` 4
  where
    trees = treeSet rows
    has r c = Set.member (r, c) trees

    go [] = 0
    go (from : rest) = sum [squaresOn from to | to <- rest] + go rest

    squaresOn (r, c) (r', c') =
      sum
        [ corner (r + dr) (c + dc) (r' + dr) (c' + dc)
        | (dr, dc) <- [(-dc', dr'), (dc', -dr')]
        ]
      where
        dr' = r' - r
        dc' = c' - c

    corner a b x y
      | has a b && has x y = 1
      | otherwise = 0

countSquares :: [[Char]] -> Integer
countSquares rows =
  sum
    [ squareAt r c side
    | (r, c) <- Set.toList trees
    , side <- [1 .. min (height - r - 1) (width - c - 1)]
    ]
  where
    height = length rows
    width = maximum (0 : map length rows)
    trees = treeSet rows

    has r c = Set.member (r, c) trees

    squareAt r c side
      | has (r + side) c && has r (c + side) && has (r + side) (c + side) = 1
      | otherwise = 0

treeSet :: [[Char]] -> Set (Int, Int)
treeSet rows =
  Set.fromList
    [ (r, c)
    | (r, row) <- zip [0 ..] rows
    , (c, cell) <- zip [0 ..] row
    , cell == '#'
    ]
