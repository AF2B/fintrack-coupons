-- | Reads the page that a tax office shows for a coupon. The offices of most states share
-- the same one.
module FinTrack.Coupons.Page
  ( readPage
  )
where

import Control.Applicative ((<|>))
import Data.Char (isAlpha, isDigit, isSpace)
import Data.Foldable (find)
import Data.List (unfoldr)
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import FinTrack.Calendar (Date)
import FinTrack.Calendar qualified as Calendar
import FinTrack.Coupons.Coupon
import FinTrack.Coupons.Key (Key)
import FinTrack.Coupons.Key qualified as Key
import FinTrack.Coupons.Markup (elementsOf, parsePage, visibleText)
import FinTrack.Coupons.Number qualified as Number
import FinTrack.Money qualified as Money

-- | What an element of the page tells.
data Part
  = Store
  | Description
  | Code
  | Amount
  | Unit
  | UnitPrice
  | ItemTotal
  | Paid
  deriving stock (Bounded, Enum, Eq)

-- | The name that the page gives to an element.
partName :: Part -> Text
partName = \case
  Store -> "txtTopo"
  Description -> "txtTit"
  Code -> "RCod"
  Amount -> "Rqtd"
  Unit -> "RUN"
  UnitPrice -> "RvlUnit"
  ItemTotal -> "valor"
  Paid -> "txtMax"

-- | Reads a page.
readPage
  :: Maybe Key
  -- ^ the key that the link already told, which wins
  -> Text
  -> Maybe Coupon
  -- ^ nothing when a part of the coupon is missing
readPage known content = do
  key <- known <|> Key.find text
  store <- lastOf Store parts
  date <- issuedOn text
  total <- lastOf Paid parts >>= Number.cents . Number.fromPage
  items <- traverse readItem (itemsOf parts)
  checked Coupon{key, store, date, total, items}
 where
  page = parsePage content
  text = visibleText page
  parts = take maximumParts (elementsOf partOf page)
  -- More than the largest coupon has.
  maximumParts = 10_000

-- | Chooses the elements that tell something. The heading above a total has the name of a
-- description too.
partOf :: [Text] -> Maybe Part
partOf names
  | "noWrap" `elem` names = Nothing
  | otherwise = find ((`elem` names) . partName) [minBound ..]

type Parts = [(Part, Text)]

lastOf :: Part -> Parts -> Maybe Text
lastOf part = lookup part . reverse

-- | The parts of each item. A description starts it, and what comes next belongs to it.
itemsOf :: Parts -> [(Text, Parts)]
itemsOf = unfoldr $ \parts -> case dropWhile ((/= Description) . fst) parts of
  [] -> Nothing
  (_, description) : rest ->
    let (item, following) = break ((== Description) . fst) rest
     in Just ((description, item), following)

readItem :: (Text, Parts) -> Maybe Item
readItem (description, parts) = do
  quantity <- valueOf Amount >>= Number.quantity . Number.fromPage
  unitPrice <- amountOf UnitPrice
  total <- amountOf ItemTotal
  pure Item{description, code = textOf Code, quantity, unit = textOf Unit, unitPrice, total}
 where
  valueOf part = afterLabel <$> lastOf part parts
  textOf = fromMaybe "" . valueOf
  amountOf = maybe (Just Money.zero) (Number.cents . Number.fromPage) . valueOf

-- | Takes @123@ from @(Código: 123 )@.
afterLabel :: Text -> Text
afterLabel text = Text.dropAround (`elem` [' ', '(', ')']) (if Text.null value then text else Text.drop 1 value)
 where
  (_, value) = Text.breakOn ":" text

-- | The day of the purchase, as in @Emissão: 15/04/2026@.
issuedOn :: Text -> Maybe Date
issuedOn text = listToMaybe (mapMaybe (dayAfterHeading . snd) (Text.breakOnAll "Emiss" text))
 where
  dayAfterHeading heading = do
    let (words', number) = Text.break isDigit heading
    if Text.all isHeading words' then parseDay (Text.take dayLength number) else Nothing
  isHeading letter = isAlpha letter || isSpace letter || letter == ':'
  parseDay written = case Text.splitOn "/" written of
    [day, month, year] -> Calendar.parseDate (Text.intercalate "-" [year, month, day])
    _ -> Nothing
  dayLength = 10
