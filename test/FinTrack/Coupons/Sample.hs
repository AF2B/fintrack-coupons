-- | A purchase that never happened, in a store that does not exist.
module FinTrack.Coupons.Sample
  ( Samples (..)
  , loadSamples
  , key
  , keyText
  , withDigit
  , link
  )
where

import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO.Utf8 qualified as Text
import FinTrack.Coupons.Key (Key)
import FinTrack.Coupons.Key qualified as Key

-- | The same kind of purchase in the two forms that the service reads.
data Samples = Samples
  { page :: Text
  , document :: Text
  }

-- | Reads the files of the samples, with a valid key in them.
loadSamples :: IO Samples
loadSamples = Samples <$> load "page.html" <*> load "document.xml"
 where
  load name = Text.replace "KEY" keyText <$> Text.readFile ("test/data/" <> name)

-- | The key of the samples.
key :: Key
key = withDigit "3526040000000000019165001000000042100000001"

-- | The characters of the key of the samples.
keyText :: Text
keyText = Key.render key

-- | Completes a key with its check digit.
withDigit :: Text -> Key
withDigit body =
  fromMaybe (error "a key of the tests") . listToMaybe $
    mapMaybe (Key.parse . (body <>) . Text.show) [0 .. 9 :: Int]

-- | The address that the QR code of the samples has.
link :: Text
link = "https://www.nfce.fazenda.sp.gov.br/qrcode?p=" <> keyText <> "|2|1"
