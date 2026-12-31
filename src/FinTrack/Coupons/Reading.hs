-- | Finds the coupon in a content, whatever it is.
module FinTrack.Coupons.Reading
  ( readCoupon
  )
where

import Data.ByteString (ByteString)
import Data.Either (fromRight)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text.Encoding (decodeLatin1, decodeUtf8')
import FinTrack.Coupons.Coupon (Coupon (..))
import FinTrack.Coupons.Document (isDocument, readDocument)
import FinTrack.Coupons.Key (Key)
import FinTrack.Coupons.Page (readPage)

-- | Reads the page of a tax office, or the XML of a fiscal document.
readCoupon
  :: Maybe Key
  -- ^ the key that the link already told, which wins
  -> ByteString
  -- ^ in UTF-8 or in Latin-1
  -> Maybe Coupon
  -- ^ nothing when a part of the coupon is missing
readCoupon known content
  | isDocument text = withKnownKey <$> readDocument text
  | otherwise = readPage known text
 where
  text = decoded content
  withKnownKey coupon = coupon{key = fromMaybe coupon.key known} :: Coupon

decoded :: ByteString -> Text
decoded content = fromRight (decodeLatin1 content) (decodeUtf8' content)
