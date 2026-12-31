-- | Finds the parts of a page or of an XML. A page does not need to be well formed.
module FinTrack.Coupons.Markup
  ( Markup
  , parsePage
  , parseXml
  , visibleText
  , elementsOf
  , inside
  , attributeOf
  )
where

import Data.Char (isControl)
import Data.List (find)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Text.HTML.TagSoup (Tag (..), parseTags)

-- | The tags of a text and what is between them.
type Markup = [Tag Text]

-- | Reads a page, without its scripts, styles and comments: nobody sees them.
parsePage :: Text -> Markup
parsePage = parseTags . withoutHidden

-- | Reads an XML.
parseXml :: Text -> Markup
parseXml = parseTags

-- | What a person reads, in one line. A control character counts as a space: nobody sees
-- it, and the ledger does not keep it.
visibleText :: Markup -> Text
visibleText markup = Text.unwords (Text.words (Text.map visible written))
 where
  written = Text.unwords [piece | TagText piece <- markup]
  visible letter = if isControl letter then ' ' else letter

-- | The text of every element that a function chooses by its classes and identifier, in
-- order. An element inside a chosen one belongs to it, and is also listed.
elementsOf :: ([Text] -> Maybe part) -> Markup -> [(part, Text)]
elementsOf choose = \case
  [] -> []
  TagOpen name attributes : rest
    | Just part <- choose (namesIn attributes) ->
        (part, shortText (contentOf name rest)) : elementsOf choose rest
  _ : rest -> elementsOf choose rest
 where
  namesIn attributes = concat [Text.words value | (name, value) <- attributes, Text.toLower name `elem` ["class", "id"]]
  -- More than any part of a coupon has. Without a limit, elements inside each other
  -- would keep the same long text many times.
  shortText content = if Text.compareLength text maximumLength == GT then "" else text
   where
    text = visibleText content
  maximumLength = 4_096

-- | What is inside an element that has just been opened. One that is never closed goes on
-- for a few tags: without that limit, a page that closes nothing would be read once for
-- each element.
contentOf :: Text -> Markup -> Markup
contentOf name = go (1 :: Int) . take maximumTags
 where
  go depth = \case
    [] -> []
    tag : rest -> case tag of
      TagClose other | isSame other -> if depth == 1 then [] else tag : go (depth - 1) rest
      TagOpen other _ | isSame other -> tag : go (depth + 1) rest
      _ -> tag : go depth rest
  isSame other = Text.toLower other == Text.toLower name
  maximumTags = 128

-- | What is inside each element of an XML with a name.
inside :: Text -> Markup -> [Markup]
inside name markup = case dropWhile (not . isStart) markup of
  [] -> []
  _ : rest -> let (content, after) = break isEnd rest in content : inside name after
 where
  isStart = \case
    TagOpen other _ -> other == name
    _ -> False
  isEnd = \case
    TagClose other -> other == name
    _ -> False

-- | The value of an attribute in the first element with a name.
attributeOf :: Text -> Text -> Markup -> Maybe Text
attributeOf element attribute markup = do
  attributes <- listToMaybe [attributes | TagOpen name attributes <- markup, name == element]
  lookup attribute attributes

-- | Removes what a person does not see. It works on the text because a script may have
-- anything that looks like a tag.
withoutHidden :: Text -> Text
withoutHidden = Text.concat . go
 where
  go text
    | Text.null rest = [visible]
    | otherwise = case find (\(start, _) -> start `begins` rest) hidden of
        Just (_, end) -> visible : " " : go (afterEnd end rest)
        Nothing -> visible : "<" : go (Text.drop 1 rest)
   where
    (visible, rest) = Text.breakOn "<" text
  hidden = [("<script", "</script"), ("<style", "</style"), ("<!--", "-->")] :: [(Text, Text)]
  start `begins` text = Text.toCaseFold (Text.take (Text.length start) text) == start

-- | What comes after the end of a hidden part, in any case. Without an end, everything
-- else is hidden, as in a browser.
afterEnd :: Text -> Text -> Text
afterEnd end text
  | Text.null rest = ""
  | Text.toCaseFold (Text.take (Text.length end) rest) == end =
      Text.drop 1 (Text.dropWhile (/= '>') rest)
  | otherwise = afterEnd end (Text.drop 1 rest)
 where
  (_, rest) = Text.breakOn (Text.take 1 end) text
