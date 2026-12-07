-- | The day registry.
--
-- One import and one list entry per day. @scripts/new-day.sh@ appends to the marked section, and
-- @test/RegistrySpec.hs@ fails if a @DayNN.hs@ module exists on disk without a matching entry —
-- which is the mistake an agent makes most often.
module Aoc.Days
  ( allDays
  , lookupDay
  ) where

import Aoc.Day (Day (..))
import qualified Aoc.Days.Day01 as Day01
import qualified Data.Map.Strict as Map

allDays :: Map.Map Int Day
allDays = Map.fromList [(dayNumber d, d) | d <- days]
  where
    days =
      [ Day01.day
      -- DAYS
      ]

lookupDay :: Int -> Maybe Day
lookupDay n = Map.lookup n allDays
