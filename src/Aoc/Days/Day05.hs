-- | Day 05: Rhythmic Factory.
--
-- Part 1: breadth-first search from 0 through at most three presses, summing distinct values;
-- there are at most @B^3@ states, with each transform proportional to the displayed digit count.
-- Part 2: take the finite closure under capped transitions, retaining only values from 0 to 9999;
-- this takes @O(10000 * B * d * log 10000)@ time and @O(10000)@ space, where @d@ is digits.
module Aoc.Days.Day05
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (readInteger)
import Data.Char (chr, digitToInt, isDigit, ord)
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Set (Set)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as T

day :: Day
day = Day {dayNumber = 5, dayPart1 = part1, dayPart2 = part2}

-- | A fancy microwave button.
data Button
  = Append Integer
  | Multiply Integer
  | Divide Integer
  | Replace Char Char
  | Octal
  | Backspace

part1 :: Text -> Answer
part1 input = show (Set.foldr (+) 0 (reachable 3 buttons))
  where
    buttons = mapMaybe parseButton (T.words input)

part2 :: Text -> Answer
part2 input = show (Set.foldr (+) 0 (reachableAll buttons))
  where
    buttons = mapMaybe parseButton (T.words input)

-- | Every display value reachable without exceeding the four-digit display limit.
reachableAll :: [Button] -> Set Integer
reachableAll buttons = go (Set.singleton 0) (Set.singleton 0)
  where
    go seen pending = case Set.minView pending of
      Nothing -> seen
      Just (value, rest) ->
        let next = Set.fromList [applyCapped button value | button <- buttons]
            fresh = Set.difference next seen
        in go (Set.union seen fresh) (Set.union rest fresh)

-- | Apply a button, leaving the value unchanged if the result would not fit on the screen.
applyCapped :: Button -> Integer -> Integer
applyCapped button value
  | result >= 0 && result <= 9999 = result
  | otherwise = value
  where
    result = apply button value

-- | Every display value reachable from 0 by at most @depth@ button presses.
reachable :: Int -> [Button] -> Set Integer
reachable depth buttons = go depth (Set.singleton 0) (Set.singleton 0)
  where
    go 0 _ acc = acc
    go remaining seen acc = go (remaining - 1) fresh acc'
      where
        frontier = foldl (\cs b -> Set.union cs (Set.map (apply b) seen)) Set.empty buttons
        acc' = Set.union acc frontier
        fresh = Set.difference frontier acc

-- | Press one button on the displayed value.
apply :: Button -> Integer -> Integer
apply (Append a) v
  | v == 0 = a
  | otherwise = v * 10 ^ length (show a) + a
apply (Multiply a) v = v * a
apply (Divide a) v
  | a <= 0 = v
  | otherwise = v `quot` a
apply (Replace from to) v = toInteger' (map replaceDigit (show v))
  where
    replaceDigit c | c == from = to | otherwise = c
apply Octal v = toInteger' (toOctalDigits v)
apply Backspace v
  | v <= 9 = 0
  | otherwise = v `quot` 10

-- | The digits of a non-negative value's octal representation, as characters.
toOctalDigits :: Integer -> String
toOctalDigits 0 = "0"
toOctalDigits v = go v ""
  where
    go 0 acc = acc
    go n acc = go (n `quot` 8) (chr (fromIntegral (n `rem` 8) + ord '0') : acc)

-- | Interpret a string of decimal digits as a number.
toInteger' :: String -> Integer
toInteger' = foldl (\acc c -> acc * 10 + toInteger (digitToInt c)) 0

-- | Parse one bracketed button token. Unrecognised tokens are dropped, keeping the parser total.
parseButton :: Text -> Maybe Button
parseButton raw
  | inner == "oct" = Just Octal
  | inner == "bksp" = Just Backspace
  | Just v <- T.stripPrefix "*" inner, Just n <- readInteger v = Just (Multiply n)
  | Just v <- T.stripPrefix "/" inner, Just n <- readInteger v = Just (Divide n)
  | Just btn <- replaceButton inner = Just btn
  | Just n <- readInteger inner = Just (Append n)
  | otherwise = Nothing
  where
    inner = stripBrackets (T.strip raw)
    stripBrackets t = case T.stripPrefix "[" t of
      Just t' -> fromMaybe t' (T.stripSuffix "]" t')
      Nothing -> t

-- | Parse an @A->B@ replace token, where @A@ is a single digit.
replaceButton :: Text -> Maybe Button
replaceButton t = case T.breakOn "->" t of
  (fromTxt, toTxt)
    | T.null toTxt -> Nothing
    | otherwise -> case T.uncons fromTxt of
        Just (c, rest)
          | T.null rest, isDigit c, Just b <- readInteger (T.drop 2 toTxt), b >= 0, b <= 9 ->
              Just (Replace c (toEnum (fromIntegral b + fromIntegral (ord '0'))))
        _ -> Nothing