-- | Visits the public page that the QR code of a coupon opens, in the site of the tax
-- office of each state. It never solves a captcha nor signs in.
module FinTrack.Coupons.TaxOffice
  ( -- * Links
    Link
  , parseLink
  , keyOf

    -- * Visits
  , TaxOffice (..)
  , Unavailable (..)
  , connect
  , through
  , isPublic
  )
where

import Control.Concurrent.QSem (newQSem, signalQSem, waitQSem)
import Control.Exception (Exception, bracketOnError, bracket_, throwIO, try)
import Control.Monad (guard, (<=<))
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as Bytes
import Data.ByteString.Lazy qualified as LazyBytes
import Data.Char (isAlphaNum, toLower)
import Data.Default (def)
import Data.Foldable (find)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Maybe (listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import FinTrack.Coupons.Key (Key)
import FinTrack.Coupons.Key qualified as Key
import Network.Connection qualified as Connection
import Network.HTTP.Client (HttpException (..), ManagerSettings (..), Request (..), Response (..))
import Network.HTTP.Client qualified as Http
import Network.HTTP.Client.Internal qualified as Http (Connection)
import Network.HTTP.Types (parseQueryText, queryTextToQuery, statusCode, statusIsSuccessful)
import Network.Socket (HostAddress, SockAddr (..), Socket)
import Network.Socket qualified as Socket
import System.Timeout (timeout)

-- | The address of a coupon, already checked.
data Link = Link
  { request :: Request
  , key :: Key
  }

-- | The access key of the coupon.
keyOf :: Link -> Key
keyOf link = link.key

-- | Reads the address that the QR code of a coupon has. It must be in a site of the
-- government, and have a valid key.
parseLink :: Text -> Maybe Link
parseLink text = do
  guard (not ("@" `Text.isInfixOf` site))
  request <- Http.parseRequest (Text.unpack site)
  guard (isGovernment request)
  key <- listToMaybe (mapMaybe (Key.find <=< snd) query)
  -- Written again because the QR code has a raw "|", which some offices refuse.
  pure Link{request = Http.setQueryString (queryTextToQuery query) request, key}
 where
  (site, parameters) = Text.breakOn "?" (Text.strip text)
  query = parseQueryText (encodeUtf8 parameters)

-- | Only a public body can register an address that ends like this, so no link takes the
-- service anywhere else.
isGovernment :: Request -> Bool
isGovernment request =
  ".gov.br" `Bytes.isSuffixOf` Bytes.map toLower (Http.host request)
    && Bytes.all isNameLetter (Http.host request)
    && Http.port request == (if Http.secure request then 443 else 80)
 where
  isNameLetter letter = isAlphaNum letter || letter == '.' || letter == '-'

-- | Who shows the page of a coupon.
newtype TaxOffice = TaxOffice
  { page :: Link -> IO (Either Unavailable ByteString)
  }

-- | Why there is no page. It never has the address, which tells the purchase.
newtype Unavailable = Unavailable Text
  deriving stock (Eq, Show)

instance Exception Unavailable

-- | Reaches the real tax offices, and only at public addresses, whatever a name means.
connect :: IO TaxOffice
connect = do
  context <- Connection.initConnectionContext
  through
    Http.defaultManagerSettings
      { managerRawConnection =
          pure (\_ host port -> openPublic host port >>= (`Http.socketConnection` chunkBytes))
      , managerTlsConnection = pure (\_ host port -> openPublic host port >>= secured context host port)
      }
 where
  chunkBytes = 8192

-- | Reaches the tax offices with other settings.
through :: ManagerSettings -> IO TaxOffice
through settings = do
  places <- newQSem maximumVisits
  manager <- Http.newManager settings{managerModifyRequest = onlyGovernment}
  pure TaxOffice{page = bracket_ (waitQSem places) (signalQSem places) . visit manager}
 where
  -- It keeps the service a polite visitor.
  maximumVisits = 8
  -- It sees every redirect too.
  onlyGovernment request
    | isGovernment request = pure request
    | otherwise = throwIO (Unavailable "it leads to another site")

visit :: Http.Manager -> Link -> IO (Either Unavailable ByteString)
visit manager link = do
  result <- timeout visitLimit (try (try (Http.withResponse request manager content)))
  pure $ case result of
    Nothing -> Left (Unavailable "it took too long")
    Just (Left failure) -> Left failure
    Just (Right (Left exception)) -> Left (Unavailable (causeOf exception))
    Just (Right (Right (status, page)))
      | statusIsSuccessful status -> Right (LazyBytes.toStrict page)
      | otherwise -> Left (Unavailable ("status " <> Text.show (statusCode status)))
 where
  request =
    link.request
      { requestHeaders = [("User-Agent", "coupon-reader/1.0")]
      , redirectCount = 5
      }
  content response = (responseStatus response,) <$> Http.brReadSome (responseBody response) maximumBytes
  maximumBytes = 2 * 1024 * 1024
  visitLimit = 15 * 1_000_000

-- | What went wrong, without the request.
causeOf :: HttpException -> Text
causeOf = \case
  HttpExceptionRequest _ cause -> Text.take causeLength (Text.show cause)
  InvalidUrlException _ _ -> "it leads to an address that is not valid"
 where
  causeLength = 200

-- | Opens a connection to a name, after checking the address that it really uses.
openPublic :: String -> Int -> IO Socket
openPublic host port = do
  addresses <- Socket.getAddrInfo (Just hints) (Just host) (Just (show port))
  address <- maybe (throwIO notPublic) pure (find isAllowed (NonEmpty.toList addresses))
  bracketOnError (Socket.openSocket address) Socket.close $ \socket ->
    socket <$ Socket.connect socket (Socket.addrAddress address)
 where
  hints = Socket.defaultHints{Socket.addrFamily = Socket.AF_INET, Socket.addrSocketType = Socket.Stream}
  isAllowed address = case Socket.addrAddress address of
    SockAddrInet _ number -> isPublic number
    _ -> False
  notPublic = Unavailable "its address is not public"

-- | Tells whether an address is in the internet, and not in this machine or network.
isPublic :: HostAddress -> Bool
isPublic address = not (isReserved (Socket.hostAddressToTuple address))
 where
  isReserved = \case
    (0, _, _, _) -> True
    (10, _, _, _) -> True
    (100, second, _, _) -> second >= 64 && second <= 127
    (127, _, _, _) -> True
    (169, 254, _, _) -> True
    (172, second, _, _) -> second >= 16 && second <= 31
    (192, 0, 0, _) -> True
    (192, 168, _, _) -> True
    (198, second, _, _) -> second == 18 || second == 19
    (first, _, _, _) -> first >= 224

secured :: Connection.ConnectionContext -> String -> Int -> Socket -> IO Http.Connection
secured context host port socket = do
  connection <-
    Connection.connectFromSocket
      context
      socket
      Connection.ConnectionParams
        { Connection.connectionHostname = host
        , Connection.connectionPort = fromIntegral port
        , Connection.connectionUseSecure = Just def
        , Connection.connectionUseSocks = Nothing
        }
  Http.makeConnection
    (Connection.connectionGetChunk connection)
    (Connection.connectionPut connection)
    (Connection.connectionClose connection)
