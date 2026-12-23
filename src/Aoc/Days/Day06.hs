-- | Day 06: Obscured Airfield.
--
-- Part 1: parse the wiring into an undirected graph, then find the vertex of minimum graph
-- eccentricity. A square grid's unique centre is exactly the light furthest from no other light,
-- so running a breadth-first search from every vertex gives every eccentricity in O(V * (V + E))
-- time (O(V^2) for a bounded-degree grid) and O(V) extra space. Ties, and the empty input, are
-- resolved deterministically by the smallest ID / zero.
--
-- Part 2: not published yet; left as "TODO".
module Aoc.Days.Day06
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines', readInteger)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Maybe (mapMaybe)
import Data.Set (Set)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as T

day :: Day
day = Day {dayNumber = 6, dayPart1 = part1, dayPart2 = part2}

part1 :: Text -> Answer
part1 input = case Map.keys graph of
  [] -> "0"
  (first : rest) -> show (fst (foldl' closer (first, eccentricity graph first) rest))
  where
    graph = parseGraph input
    closer best@(bestNode, bestEcc) node =
      let ecc = eccentricity graph node
       in if (ecc, node) < (bestEcc, bestNode) then (node, ecc) else best

part2 :: Text -> Answer
part2 _input = "TODO"

-- | Build an undirected adjacency map from @A-B,C,D@ instruction lines.
parseGraph :: Text -> Map Integer [Integer]
parseGraph = foldl' addLine Map.empty . lines'

addLine :: Map Integer [Integer] -> Text -> Map Integer [Integer]
addLine graph line = case T.breakOn "-" line of
  (left, rest)
    | T.null rest -> graph
    | Just a <- readInteger left ->
        foldl' (connect a) graph (mapMaybe readInteger (T.splitOn "," (T.drop 1 rest)))
  _ -> graph
  where
    connect a g b
      | a == b = g
      | otherwise =
          Map.insertWith (++) a [b] (Map.insertWith (++) b [a] g)

-- | Maximum shortest-path distance from a vertex, by layered breadth-first search.
eccentricity :: Map Integer [Integer] -> Integer -> Integer
eccentricity graph start = go (Set.singleton start) (Set.singleton start) 0
  where
    go :: Set Integer -> Set Integer -> Integer -> Integer
    go frontier seen depth
      | Set.null fresh = depth
      | otherwise = go fresh (Set.union seen fresh) (depth + 1)
      where
        next = Set.unions . map neighbours . Set.toList $ frontier
        fresh = next `Set.difference` seen
        neighbours node = Set.fromList (Map.findWithDefault [] node graph)
