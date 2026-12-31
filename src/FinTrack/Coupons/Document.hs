-- | Reads the XML of a fiscal document, which a store sends or a tax office returns. It
-- also has who bought it, and that part is never read.
module FinTrack.Coupons.Document
  ( isDocument
  , readDocument
  )
where

import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import FinTrack.Calendar qualified as Calendar
import FinTrack.Coupons.Coupon
import FinTrack.Coupons.Key qualified as Key
import FinTrack.Coupons.Markup (Markup, attributeOf, inside, parseXml, visibleText)
import FinTrack.Coupons.Number qualified as Number
import FinTrack.Money qualified as Money

-- | Tells whether a content has a fiscal document. A script may have its name alone.
isDocument :: Text -> Bool
isDocument = Text.isInfixOf ("<" <> documentElement)

documentElement :: Text
documentElement = "infNFe"

-- | Reads a document.
readDocument
  :: Text
  -> Maybe Coupon
  -- ^ nothing when a part of the coupon is missing
readDocument content = do
  identifier <- attributeOf documentElement "Id" xml
  key <- Key.parse (fromMaybe identifier (Text.stripPrefix "NFe" identifier))
  document <- listToMaybe (inside documentElement xml)
  store <- textAt ["emit", "xNome"] document
  date <- textAt ["ide", "dhEmi"] document >>= Calendar.parseDate . Text.take dayLength
  total <- textAt ["total", "ICMSTot", "vNF"] document >>= Number.cents
  items <- traverse readItem (concatMap (inside "prod") (inside "det" document))
  checked Coupon{key, store, date, total, items}
 where
  xml = parseXml content
  dayLength = 10

readItem :: Markup -> Maybe Item
readItem product' = do
  quantity <- field "qCom" >>= Number.quantity
  unitPrice <- field "vUnCom" >>= Number.cents
  price <- field "vProd" >>= Number.cents
  discount <- maybe (Just Money.zero) Number.cents (field "vDesc")
  pure
    Item
      { description = text "xProd"
      , code = text "cProd"
      , quantity
      , unit = text "uCom"
      , unitPrice
      , total = Money.subtract discount price
      }
 where
  field name = textAt [name] product'
  text = fromMaybe "" . field

-- | The text of an element, by the names of the ones that it is in.
textAt :: [Text] -> Markup -> Maybe Text
textAt path xml = visibleText <$> foldl' step (Just xml) path
 where
  step found name = found >>= listToMaybe . inside name
