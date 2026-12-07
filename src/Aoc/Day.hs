-- | The contract every day implements.
--
-- A day module is one value; the registry maps day numbers to these. Keeping the type this
-- plain (strings in, string out) means 25 modules never have to agree on a parsing strategy:
-- each day parses its own input inside @part1@/@part2@ via the helpers in "Aoc.Input".
module Aoc.Day
  ( Answer
  , Day (..)
  ) where

import Data.Text (Text)

-- | A puzzle answer. Always 'show'n from an 'Integer' in practice; a 'String' so the rare
-- non-numeric answer does not force a type change across the registry.
type Answer = String

data Day = Day
  { dayNumber :: Int
  -- ^ 1..25, and it must match the module name.
  , dayPart1 :: Text -> Answer
  , dayPart2 :: Text -> Answer
  -- ^ May be @const \"TODO\"@ until part two is published.
  }
