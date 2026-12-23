-- | Day 06: Obscured Airfield.
--
-- Part 1 builds the undirected graph, finds the four degree-two corners, and breadth-first
-- searches from each corner; the centre uniquely minimises the maximum corner distance.
-- Part 2 reconstructs grid coordinates from distances to three corners, then tries the eight
-- rotations/reflections that place lights 1, 2 and 3 at their given coordinates.
-- Both parts take O((V + E) log V) time and O(V + E) space.
module Aoc.Days.Day06
  ( day
  ) where

import Aoc.Day (Answer, Day (..))
import Aoc.Input (lines', readInteger)
import Data.List (sortOn)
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

type Coord = (Integer, Integer)

part1 :: Text -> Answer
part1 input = maybe "0" show (middleLight (parseGraph input))

part2 :: Text -> Answer
part2 input =
  case gridCoordinates (parseGraph input) >>= orientToTargets of
    Nothing -> "0"
    Just coordinates ->
      maybe "0" formatCoord (Map.lookup 2026 coordinates)

-- | Format a coordinate pair the way the puzzle states it, for example @12,22@.
formatCoord :: Coord -> Answer
formatCoord (x, y) = show x <> "," <> show y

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

-- | Reconstruct integer grid coordinates for every light.
--
-- The graph is a full rectangular grid, so one corner is the origin and its two neighbouring
-- corners define the axes. A light's distances to the origin and to one neighbouring corner give
-- its two coordinates by solving @d0 = x + y@ and @dA = (a - x) + y@.
gridCoordinates :: Graph -> Maybe (Map Integer Coord)
gridCoordinates graph
  | Map.null graph = Nothing
  | Map.size graph == 1 =
      case Map.keys graph of
        [vertex] -> Just (Map.singleton vertex (0, 0))
        _ -> Nothing
  | otherwise =
      case findFrame graph of
        Nothing -> Nothing
        Just (_, across, d0) ->
          let dAcross = bfs graph across
              width = Map.findWithDefault 0 across d0
          in Map.traverseWithKey (\vertex _ -> coordinate d0 dAcross width vertex) graph
  where
    coordinate d0 dAcross width vertex = do
      distance0 <- Map.lookup vertex d0
      distanceAcross <- Map.lookup vertex dAcross
      let numerator = distance0 - distanceAcross + width
      if odd numerator
        then Nothing
        else
          let x = numerator `quot` 2
              y = distance0 - x
          in if x < 0 || y < 0
               then Nothing
               else Just (x, y)

-- | Pick a corner, one of its neighbouring corners, and the BFS distances from that origin.
findFrame :: Graph -> Maybe (Integer, Integer, Map Integer Integer)
findFrame graph =
  case [vertex | (vertex, neighbours) <- Map.toList graph, Set.size neighbours == 2] of
    [] -> Nothing
    (origin : rest) ->
      let d0 = bfs graph origin
          cornerDistances =
            [ (corner, distance)
            | corner <- rest
            , Just distance <- [Map.lookup corner d0]
            ]
      in case sortOn (negate . snd) cornerDistances of
           [(_, _), (across, _), (_, _)] -> Just (origin, across, d0)
           _ -> Nothing

-- | Rotate, reflect, and translate the reconstructed grid so lights 1, 2, and 3 match.
orientToTargets :: Map Integer Coord -> Maybe (Map Integer Coord)
orientToTargets coordinates = do
  p1 <- Map.lookup 1 coordinates
  p2 <- Map.lookup 2 coordinates
  p3 <- Map.lookup 3 coordinates
  transform <- firstMatching p1 p2 p3
  let move point =
        let (x, y) = transform point
            (x1, y1) = transform p1
            (targetX, targetY) = target1
        in (x - x1 + targetX, y - y1 + targetY)
  if move p2 == target2 && move p3 == target3
    then Just (Map.map move coordinates)
    else Nothing
  where
    target1 = (47, 30)
    target2 = (29, 59)
    target3 = (56, 35)

-- | The first of the eight grid isometries that sends lights 2 and 3 to their targets.
firstMatching :: Coord -> Coord -> Coord -> Maybe (Coord -> Coord)
firstMatching p1 p2 p3 =
  case
    [ transform
    | transform <- transforms
    , let moved point =
            let (x, y) = transform point
                (x1, y1) = transform p1
                (targetX, targetY) = target1
            in (x - x1 + targetX, y - y1 + targetY)
    , moved p2 == target2
    , moved p3 == target3
    ] of
    (transform : _) -> Just transform
    [] -> Nothing
  where
    target1 = (47, 30)
    target2 = (29, 59)
    target3 = (56, 35)

-- | The eight rotations and reflections of the integer grid.
transforms :: [Coord -> Coord]
transforms =
  [ \(x, y) -> (x, y)
  , \(x, y) -> (x, -y)
  , \(x, y) -> (-x, y)
  , \(x, y) -> (-x, -y)
  , \(x, y) -> (y, x)
  , \(x, y) -> (y, -x)
  , \(x, y) -> (-y, x)
  , \(x, y) -> (-y, -x)
  ]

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
