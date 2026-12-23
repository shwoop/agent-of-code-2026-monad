-- | Day 05: Rhythmic Factory.
--
-- Part 1 breadth-first searches display values from zero through three presses and sums each
-- distinct value once. Part 2 searches the whole finite graph, rejecting results above 9999.
-- With B buttons, part 1 takes O(B^3 log V) time and O(B^3) space; part 2 takes
-- O(10000 B log 10000) time and O(10000) space in the worst case.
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
part1 input = show (sumValues (reachable (Just 3) Nothing buttons))
  where
    buttons = mapMaybe parseButton (T.words input)

part2 :: Text -> Answer
part2 input = show (sumValues (reachable Nothing (Just 9999) buttons))
  where
    buttons = mapMaybe parseButton (T.words input)

sumValues :: Set Integer -> Integer
sumValues = Set.foldr (+) 0

-- | Every display value reachable within the optional depth and display-value limits.
-- A 'Nothing' depth means unbounded; a 'Nothing' value limit means no four-digit cap.
reachable :: Maybe Int -> Maybe Integer -> [Button] -> Set Integer
reachable maxDepth maxValue buttons = go maxDepth (Set.singleton 0) (Set.singleton 0)
  where
    go remaining frontier acc
      | maybe False (<= 0) remaining = acc
      | Set.null fresh = acc'
      | otherwise = go (fmap (\n -> n - 1) remaining) fresh acc'
      where
        next =
          Set.fromList
            [ step maxValue button value
            | button <- buttons
            , value <- Set.toList frontier
            ]
        acc' = Set.union acc next
        fresh = Set.difference next acc

-- | Apply a button, leaving the value unchanged if it would violate the display limit.
step :: Maybe Integer -> Button -> Integer -> Integer
step maxValue button value =
  let result = apply button value
  in case maxValue of
       Just limit | result < 0 || result > limit -> value
       _ -> result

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
  | Just v <- T.stripPrefix "*" inner, Just n <- readInteger v, n >= 0 = Just (Multiply n)
  | Just v <- T.stripPrefix "/" inner, Just n <- readInteger v, n >= 0 = Just (Divide n)
  | Just btn <- replaceButton inner = Just btn
  | Just n <- readInteger inner, n >= 0 = Just (Append n)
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