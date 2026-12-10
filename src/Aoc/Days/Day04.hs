-- | Day 04: Perilous Pier.
--
-- Part 1: for each barcode, try instruction lengths 1..n; a length p works iff every residue
-- class modulo p has at most one distinct known colour. Each test stops at the first conflict,
-- so this is O(n^2) time and O(n) space per barcode in the worst case.
-- Part 2: remove the newlines and run the same test on the whole barcode, giving O(N^2) time and
-- O(N) space worst case; early exit keeps typical inputs fast.
module Aoc.Days.Day04
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines')
import Data.IntMap.Strict (IntMap)
import qualified Data.IntMap.Strict as IntMap
import Data.Text (Text)
import qualified Data.Text as T

day :: Day
day = Day {dayNumber = 4, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 input = show (sum (map (minInstructions . T.unpack) (lines' input)))

part2 :: Text -> Answer
part2 input = show (minInstructions (T.unpack (T.filter isNotNewline input)))
  where
    isNotNewline c = c /= '\n' && c /= '\r'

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
    works p = go IntMap.empty (zip [0 ..] barcode)
      where
        go :: IntMap Char -> [(Int, Char)] -> Bool
        go _ [] = True
        go seen ((i, c) : rest)
          | c == '?' = go seen rest
          | otherwise = case IntMap.lookup (i `rem` p) seen of
              Nothing -> go (IntMap.insert (i `rem` p) c seen) rest
              Just c' -> c' == c && go seen rest
