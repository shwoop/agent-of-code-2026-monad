-- | Parsing helpers shared by every day.
--
-- Everything here is total: the @Maybe@-returning readers exist so day modules never reach for
-- 'read' or 'head' and never blow up on a puzzle input the author did not anticipate.
module Aoc.Input
  ( readInt
  , readInteger
  , lines'
  , groups
  , digits
  , grid
  , at
  ) where

import Data.Char (isDigit)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import qualified Data.Text as T

-- | A single integer, trimmed. @Nothing@ for anything else (including empty input).
readInt :: Text -> Maybe Int
readInt t = case reads (T.unpack (T.strip t)) of
  [(n, "")] -> Just n
  _ -> Nothing

-- | As 'readInt', but 'Integer': AoC answers routinely exceed 32 bits, so prefer this.
readInteger :: Text -> Maybe Integer
readInteger t = case reads (T.unpack (T.strip t)) of
  [(n, "")] -> Just n
  _ -> Nothing

-- | 'T.lines' without empty lines, with trailing whitespace stripped. What AoC actually wants
-- most of the time.
lines' :: Text -> [Text]
lines' = filter (not . T.null) . map T.stripEnd . T.lines

-- | Split on blank lines: the classic AoC "records separated by an empty line" shape.
-- Empty groups are dropped, so leading/trailing blank lines cannot produce @[]@ records.
groups :: Text -> [[Text]]
groups = filter (not . null) . go . T.lines
  where
    go [] = []
    go xs =
      let (block, rest) = break (T.null . T.strip) xs
       in map T.stripEnd block : case rest of
            [] -> []
            (_ : more) -> go more

-- | Every integer in the text, in order. Splitting on non-numeric characters means
-- @\"pos=<1,2>\"@ yields @[1,2]@ without a bespoke parser.
digits :: Text -> [Integer]
digits = mapMaybe readInteger . T.split (not . numeric)
  where
    numeric c = isDigit c || c == '-'

-- | A rectangular grid of characters, one list per row.
grid :: Text -> [[Char]]
grid = map T.unpack . T.lines

-- | Grid lookup as @(row, column)@. Out-of-bounds is 'Nothing', never an exception.
at :: [[Char]] -> (Int, Int) -> Maybe Char
at rows (r, c)
  | r < 0 || c < 0 = Nothing
  | otherwise = case drop r rows of
      (row : _) -> case drop c row of
        (ch : _) -> Just ch
        [] -> Nothing
      [] -> Nothing
