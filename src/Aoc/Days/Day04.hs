-- | Day 04: Perilous Pier.
--
-- Part 1: for each barcode, try instruction lengths 1..n in increasing order; length p works
-- iff each residue class modulo p contains at most one distinct known colour, because repetition
-- forces every position in a class to take the class's single colour. Sum the first working p.
-- Checking one p is one pass over the line, so O(n^2) time per barcode and O(n) space.
module Aoc.Days.Day04
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines')
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T

day :: Day
day = Day {dayNumber = 4, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 input = show (sum (map (minInstructions . T.unpack) (lines' input)))

part2 :: Text -> Answer
part2 _input = "TODO"

-- | Smallest instruction length whose repetition can produce the barcode.
--
-- Length @n@ always works for a non-empty barcode (no two positions are @n@ apart), so the
-- fallback is only reached for the empty string, where it yields 0.
minInstructions :: String -> Integer
minInstructions barcode =
  case filter works [1 .. length barcode] of
    (p : _) -> fromIntegral p
    [] -> fromIntegral (length barcode)
  where
    works p = go Map.empty (zip [0 ..] barcode)
      where
        go :: Map Integer Char -> [(Integer, Char)] -> Bool
        go _ [] = True
        go seen ((i, c) : rest)
          | c == '?' = go seen rest
          | otherwise = case Map.lookup (i `mod` fromIntegral p) seen of
              Nothing -> go (Map.insert (i `mod` fromIntegral p) c seen) rest
              Just c' -> c' == c && go seen rest
