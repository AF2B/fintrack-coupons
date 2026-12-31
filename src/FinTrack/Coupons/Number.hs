-- | The numbers of a coupon, read exactly. What a coupon has beyond the last digit that
-- is kept is rounded, half up.
module FinTrack.Coupons.Number
  ( cents
  , quantity
  , fromPage
  )
where

import Control.Monad (guard)
import Data.Char (isDigit)
import Data.Text (Text)
import Data.Text qualified as Text
import FinTrack.Coupons.Coupon (Quantity (..))
import FinTrack.Decimal qualified as Decimal
import FinTrack.Money (Cents)
import FinTrack.Money qualified as Money

-- | Reads an amount with a point before the decimals.
cents :: Text -> Maybe Cents
cents = fmap Money.cents . inUnitsOf 100

-- | Reads a quantity with a point before the decimals.
quantity :: Text -> Maybe Quantity
quantity = fmap Quantity . inUnitsOf 10_000

-- | Reads a number as how many of its smallest units it has.
inUnitsOf :: Rational -> Text -> Maybe Integer
inUnitsOf units text = do
  guard (Text.all (\letter -> isDigit letter || letter == '.') text)
  number <- Decimal.parse text
  pure (Money.roundHalfAway (toRational number * units))

-- | Writes a number of a page, such as @1.234,5@, with a point before the decimals. A few
-- pages already have it, as in @1.0000@.
fromPage :: Text -> Text
fromPage text = Text.replace "," "." (if isGrouped then Text.filter (/= '.') text else text)
 where
  whole = Text.takeWhile (/= ',') text
  isGrouped = case Text.splitOn "." whole of
    first : thousands@(_ : _) ->
      Text.length first `elem` [1 .. digitsInGroup] && all ((== digitsInGroup) . Text.length) thousands
    _ -> False
  digitsInGroup = 3
