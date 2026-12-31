-- | A purchase, as the store declared it to the tax office.
module FinTrack.Coupons.Coupon
  ( Coupon (..)
  , Item (..)
  , Quantity (..)
  , checked
  )
where

import Control.Monad (guard)
import Data.Aeson (ToJSON (..), object, (.=))
import Data.Text (Text)
import Data.Text qualified as Text
import FinTrack.Calendar (Date)
import FinTrack.Coupons.Key (Key)
import FinTrack.Money (Cents)
import FinTrack.Money qualified as Money

-- | What was bought, where and for how much. It never tells who bought it.
data Coupon = Coupon
  { key :: Key
  , store :: Text
  , date :: Date
  , total :: Cents
  -- ^ what was paid, after every discount
  , items :: [Item]
  }
  deriving stock (Eq, Show)

instance ToJSON Coupon where
  toJSON coupon =
    object
      [ "access_key" .= coupon.key
      , "store" .= coupon.store
      , "date" .= coupon.date
      , "total_cents" .= coupon.total
      , "items" .= coupon.items
      ]

-- | A line of the coupon.
data Item = Item
  { description :: Text
  , code :: Text
  -- ^ the one of the store: another store has another for the same product
  , quantity :: Quantity
  , unit :: Text
  , unitPrice :: Cents
  -- ^ rounded to the cent: fuel, for instance, has a third digit
  , total :: Cents
  }
  deriving stock (Eq, Show)

instance ToJSON Item where
  toJSON item =
    object
      [ "description" .= item.description
      , "code" .= item.code
      , "quantity_e4" .= item.quantity
      , "unit" .= item.unit
      , "unit_price_cents" .= item.unitPrice
      , "total_cents" .= item.total
      ]

-- | How much was bought, in ten-thousandths of the unit: the most precise that a coupon
-- has.
newtype Quantity = Quantity Integer
  deriving stock (Show)
  deriving newtype (Eq, Ord, ToJSON)

-- | Gives the coupon back when it is complete, and its values are the ones that the
-- ledger accepts.
checked :: Coupon -> Maybe Coupon
checked coupon = do
  guard (isName coupon.store)
  guard (coupon.total > Money.zero && coupon.total <= Money.maximumAmount)
  guard (not (null coupon.items) && null (drop maximumItems coupon.items))
  guard (all isComplete coupon.items)
  pure coupon
 where
  maximumItems = 1_000

-- | An item may cost nothing, such as a gift.
isComplete :: Item -> Bool
isComplete item =
  isName item.description
    && isShort item.code
    && isShort item.unit
    && item.quantity > Quantity 0
    && item.quantity <= maximumQuantity
    && item.unitPrice `isUpTo` maximumUnitPrice
    && item.total `isUpTo` Money.maximumAmount
 where
  amount `isUpTo` limit = amount >= Money.zero && amount <= limit
  maximumQuantity = Quantity (100_000 * 10_000)
  maximumUnitPrice = Money.cents 100_000_000

isName, isShort :: Text -> Bool
isName text = not (Text.null text) && isShort text
isShort text = Text.compareLength text maximumLength /= GT
 where
  maximumLength = 200
