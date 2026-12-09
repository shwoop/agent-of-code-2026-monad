-- | Day 03: Foggy Forest.
--
-- Part 1 parses the map into a set of tree cells, then tries every side length that fits from
-- each tree as the square's top-left corner and tests the other three corners for membership.
-- That visits each square exactly once in O(T * min(R,C) * log T) time and O(T) space.
-- Part 2 is not requested by this issue, so it remains a total placeholder.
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
part2 _input = "TODO"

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
    trees :: Set (Int, Int)
    trees =
      Set.fromList
        [ (r, c)
        | (r, row) <- zip [0 ..] rows
        , (c, cell) <- zip [0 ..] row
        , cell == '#'
        ]

    has r c = Set.member (r, c) trees

    squareAt r c side
      | has (r + side) c && has r (c + side) && has (r + side) (c + side) = 1
      | otherwise = 0
