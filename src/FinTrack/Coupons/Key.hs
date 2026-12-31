-- | The access key: what identifies a fiscal document in the whole country.
module FinTrack.Coupons.Key
  ( Key
  , parse
  , render
  , find
  )
where

import Control.Monad (guard)
import Data.Aeson (ToJSON)
import Data.Char (isAsciiUpper, isDigit, ord)
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text

-- | A key with the right check digit.
newtype Key = Key Text
  deriving stock (Show)
  deriving newtype (Eq, ToJSON)

-- | Writes the 44 characters.
render :: Key -> Text
render (Key text) = text

-- | Reads a key, with or without spaces.
parse :: Text -> Maybe Key
parse text = do
  guard (Text.length compact == keyLength && hasFormat compact)
  (body, digit) <- Text.unsnoc compact
  guard (checkDigit body == digitValue digit)
  pure (Key compact)
 where
  compact = Text.filter (/= ' ') text

-- | Finds the first valid key of a text, where it may be in groups of four characters.
-- The candidates overlap: a year right before the key looks like its first group.
find :: Text -> Maybe Key
find = listToMaybe . mapMaybe parse . take maximumCandidates . mapMaybe candidate . Text.tails
 where
  -- A page that is only digits would have one at each of them.
  maximumCandidates = 1_000

-- | The key that may be at the start of a text. Every key starts with digits.
candidate :: Text -> Maybe Text
candidate text = do
  (first, _) <- Text.uncons text
  guard (isDigit first)
  Text.concat <$> groupsFrom (keyLength `div` groupLength) text

groupsFrom :: Int -> Text -> Maybe [Text]
groupsFrom 0 _ = Just []
groupsFrom count text = do
  let (group, rest) = Text.splitAt groupLength text
  guard (Text.length group == groupLength && Text.all isKeyCharacter group)
  (group :) <$> groupsFrom (count - 1) (dropSpace rest)
 where
  dropSpace rest = fromMaybe rest (Text.stripPrefix " " rest)

-- | The number of a company, between the date and the rest, has letters since 2026.
hasFormat :: Text -> Bool
hasFormat text = Text.all isDigit (before <> after) && Text.all isKeyCharacter company
 where
  (before, fromCompany) = Text.splitAt 6 text
  (company, after) = Text.splitAt 12 fromCompany

-- | Each character has a weight, from 2 to 9 and over again, starting from the last one.
checkDigit :: Text -> Int
checkDigit body = if rest <= 1 then 0 else modulus - rest
 where
  rest = sum (zipWith (*) weights (map digitValue (Text.unpack (Text.reverse body)))) `mod` modulus
  weights = cycle [2 .. 9]
  modulus = 11

-- | A letter counts from the same place as a digit.
digitValue :: Char -> Int
digitValue character = ord character - ord '0'

isKeyCharacter :: Char -> Bool
isKeyCharacter character = isDigit character || isAsciiUpper character

keyLength, groupLength :: Int
keyLength = 44
groupLength = 4
