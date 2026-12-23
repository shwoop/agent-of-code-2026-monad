-- | Day 06: Obscured Airfield.
--
-- Part 1 builds the undirected graph, finds the four degree-two corners, and breadth-first
-- searches from each corner. On an odd square grid the centre uniquely minimises the maximum
-- distance to those corners; this takes O((V + E) log V) time and O(V + E) space.
-- Part 2 is not requested in this issue and remains a TODO.
module Aoc.Days.Day06
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines', readInteger)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Maybe (mapMaybe)
import qualified Data.Sequence as Seq
import Data.Set (Set)
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as T

day :: Day
day = Day {dayNumber = 6, dayPart1 = part1, dayPart2 = part2}

type Graph = Map Integer (Set Integer)

part1 :: Text -> Answer
part1 input = maybe "0" show (middleLight (parseGraph input))

part2 :: Text -> Answer
part2 _input = "TODO"

-- | Return the unique light minimising its greatest distance to the four corners.
middleLight :: Graph -> Maybe Integer
middleLight graph
  | Map.null graph = Nothing
  | Map.size graph == 1 =
      case Map.keys graph of
        [vertex] -> Just vertex
        _ -> Nothing
  | otherwise =
      case corners of
        [first, second, third, fourth] ->
          let scores = foldl addCorner Map.empty [first, second, third, fourth]
          in if Map.size scores == Map.size graph
               then bestCentre scores
               else Nothing
        _ -> Nothing
  where
    corners =
      [ vertex
      | (vertex, neighbours) <- Map.toList graph
      , Set.size neighbours == 2
      ]
    addCorner scores corner = Map.unionWith max scores (bfs graph corner)

-- | Keep the light with the smallest score, using its ID to break malformed-input ties.
bestCentre :: Map Integer Integer -> Maybe Integer
bestCentre scores =
  case Map.foldlWithKey' choose Nothing scores of
    Just (_, vertex) -> Just vertex
    Nothing -> Nothing
  where
    choose best vertex score =
      case best of
        Nothing -> Just (score, vertex)
        Just (bestScore, bestVertex)
          | score < bestScore -> Just (score, vertex)
          | score == bestScore && vertex < bestVertex -> Just (score, vertex)
          | otherwise -> Just (bestScore, bestVertex)

-- | Breadth-first distances from one light, using a queue and a visited set.
bfs :: Graph -> Integer -> Map Integer Integer
bfs graph start = go (Seq.singleton (start, 0)) Set.empty Map.empty
  where
    go queue visited distances =
      case Seq.viewl queue of
        Seq.EmptyL -> distances
        vertexDistance Seq.:< rest ->
          let (vertex, distance) = vertexDistance
          in if Set.member vertex visited
               then go rest visited distances
               else
                 let visited' = Set.insert vertex visited
                     distances' = Map.insert vertex distance distances
                     neighbours = Map.findWithDefault Set.empty vertex graph
                     next =
                       [ (neighbour, distance + 1)
                       | neighbour <- Set.toList neighbours
                       , not (Set.member neighbour visited')
                       ]
                 in go (rest Seq.>< Seq.fromList next) visited' distances'

-- | Parse each instruction and add both directions of every connection.
parseGraph :: Text -> Graph
parseGraph input = foldl addLine Map.empty (lines' input)
  where
    addLine graph line =
      case parseLine line of
        Nothing -> graph
        Just (source, targets) ->
          let withSource = Map.insertWith Set.union source Set.empty graph
          in foldl (addEdge source) withSource targets

    addEdge source graph target =
      Map.insertWith Set.union source (Set.singleton target)
        (Map.insertWith Set.union target (Set.singleton source) graph)

-- | Parse @source-target,target@ without throwing on malformed instructions.
parseLine :: Text -> Maybe (Integer, [Integer])
parseLine line =
  case T.breakOn "-" line of
    (source, rest)
      | not (T.null rest), Just sourceId <- readInteger source ->
          Just (sourceId, mapMaybe readInteger (T.splitOn "," (T.drop 1 rest)))
    _ -> Nothing
