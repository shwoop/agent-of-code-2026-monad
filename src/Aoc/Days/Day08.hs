-- | Day 08: read a password from an anticryptographically extended seed.
--
-- Step @n@ appends the reverse of the 0-based interval @[n-1, 2n-1)@ of the prefix, whose
-- length is @m + n*(n-1)/2@ for a seed of length @m@. To read one character at absolute
-- position @k@, locate the step containing it by binary search on those triangular numbers,
-- then follow its source position in the older prefix. Since the source is @O(sqrt k)@, a
-- chain of at most @O(log log k)@ hops reaches the seed. Part 1 takes @O(L log K)@ time
-- for an @L@-character password ending at position @K@, and @O(L)@ space (no full string).
-- Part 2 is not requested by this issue, so it stays a total placeholder.
module Aoc.Days.Day08
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines', readInteger)
import Data.Text (Text)
import qualified Data.Text as T

day :: Day
day = Day {dayNumber = 8, dayPart1 = part1, dayPart2 = part2}

-- | The three labelled fields of the puzzle input.
data Params = Params
  { seed :: Text
  , passwordStart :: Integer
  , passwordLength :: Integer
  }

part1 :: Text -> Answer
part1 input = case parseParams input of
  Nothing -> ""
  Just params -> maybe "" id (password params)

part2 :: Text -> Answer
part2 _input = "TODO"

-- | Parse the labelled lines, tolerating blank lines and field order.
parseParams :: Text -> Maybe Params
parseParams input = do
  fields <- traverse labelledField (lines' input)
  s <- lookup "seed" fields
  start <- lookup "password start" fields >>= readInteger
  len <- lookup "password length" fields >>= readInteger
  pure (Params s start len)

labelledField :: Text -> Maybe (Text, Text)
labelledField line = case T.breakOn ":" line of
  (key, rest)
    | not (T.null rest) ->
        Just (T.toCaseFold (T.strip key), T.strip (T.drop 1 rest))
  _ -> Nothing

-- | Build the requested slice one character at a time, without building the prefix.
password :: Params -> Maybe String
password params
  | T.null (seed params) = Nothing
  | passwordStart params < 1 = Nothing
  | passwordLength params < 0 = Nothing
  | otherwise =
      traverse
        (charAt (T.unpack (seed params)))
        [passwordStart params - 1 .. passwordStart params + passwordLength params - 2]

-- | Character at a 0-based absolute position in the infinitely extended stream.
charAt :: [Char] -> Integer -> Maybe Char
charAt chars = go
  where
    seedLen = fromIntegral (length chars) :: Integer

    go pos
      | pos < 0 = Nothing
      | pos < seedLen = seedChar pos chars
      | otherwise =
          let q = pos - seedLen
              n = stepContaining q
              base = triangular n
              offset = q - base
              source = 2 * n - 2 - offset
              prefixLen = seedLen + base
           in if source < 0 || source >= prefixLen
                then Nothing
                else go source

-- | Position @pos@ in a finite seed list.
seedChar :: Integer -> [Char] -> Maybe Char
seedChar _ [] = Nothing
seedChar pos (c : cs)
  | pos == 0 = Just c
  | otherwise = seedChar (pos - 1) cs

-- | The step whose appended block starts at @triangular n@; @q@ must be nonnegative.
stepContaining :: Integer -> Integer
stepContaining q = search 1 upper
  where
    upper = grow 1
    grow hi
      | triangular hi <= q = grow (hi * 2)
      | otherwise = hi
    search lo hi
      | lo + 1 >= hi = lo
      | triangular mid <= q = search mid hi
      | otherwise = search lo mid
      where
        mid = (lo + hi) `div` 2

triangular :: Integer -> Integer
triangular n = n * (n - 1) `div` 2
