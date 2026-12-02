/// Bundled product artwork. Issuer sources are listed in assets/credit_cards/NOTICE.txt.
/// Keep existing IDs stable because saved cards reference them across devices.
class CreditCardProduct {
  const CreditCardProduct(this.id, this.issuer, this.name, {this.filename});

  final String id;
  final String issuer;
  final String name;
  final String? filename;

  String get label => '$issuer $name';
  String get asset => 'assets/credit_cards/${filename ?? '$id.webp'}';
}

const creditCardProducts = <CreditCardProduct>[
  CreditCardProduct("bca-card-platinum", "BCA", "Card Platinum"),
  CreditCardProduct("bcaEveryday", "BCA", "Everyday Card",
      filename: "bca-everyday.webp"),
  CreditCardProduct("bca-jcb-black", "BCA", "JCB Black"),
  CreditCardProduct(
      "bca-kartu-kredit-indonesia", "BCA", "Kartu Kredit Indonesia"),
  CreditCardProduct("bca-mastercard-black", "BCA", "Mastercard Black"),
  CreditCardProduct("bca-mastercard-world", "BCA", "Mastercard World"),
  CreditCardProduct("bca-singapore-airlines-pps-club-visa-infinite", "BCA",
      "Singapore Airlines PPS Club Visa Infinite"),
  CreditCardProduct("bca-singapore-airlines-visa-infinite", "BCA",
      "Singapore Airlines Visa Infinite"),
  CreditCardProduct("bca-singapore-airlines-visa-signature", "BCA",
      "Singapore Airlines Visa Signature"),
  CreditCardProduct("bcaVisaBatman", "BCA", "Visa Batman",
      filename: "bca-visa-batman.webp"),
  CreditCardProduct("bri-btn-gold-card", "BRI", "BTN Gold Card"),
  CreditCardProduct("bri-btn-platinum-card", "BRI", "BTN Platinum Card"),
  CreditCardProduct("bri-business-card", "BRI", "Business Card"),
  CreditCardProduct("bri-corporate-card", "BRI", "Corporate Card"),
  CreditCardProduct("bri-distribution-card", "BRI", "Distribution Card"),
  CreditCardProduct("bri-easy-card", "BRI", "Easy Card"),
  CreditCardProduct("bri-kki-virtual", "BRI", "KKI Virtual"),
  CreditCardProduct(
      "bri-kartu-kredit-indonesia", "BRI", "Kartu Kredit Indonesia"),
  CreditCardProduct("bri-nex-card", "BRI", "Nex Card"),
  CreditCardProduct("bri-ovo-u-card", "BRI", "OVO U Card"),
  CreditCardProduct("bri-paper-space-card", "BRI", "Paper Space Card"),
  CreditCardProduct("bri-paper-universe-card", "BRI", "Paper Universe Card"),
  CreditCardProduct("bri-platinum", "BRI", "Platinum"),
  CreditCardProduct("bri-raya-card", "BRI", "Raya Card"),
  CreditCardProduct("bri-samsung-credit-card-platinum", "BRI",
      "Samsung Credit Card Platinum"),
  CreditCardProduct("bri-samsung-credit-card-signature", "BRI",
      "Samsung Credit Card Signature"),
  CreditCardProduct("bri-tokopedia-card", "BRI", "Tokopedia Card"),
  CreditCardProduct("bri-touch", "BRI", "Touch"),
  CreditCardProduct(
      "bri-traveloka-paylater-card", "BRI", "Traveloka Paylater Card"),
  CreditCardProduct("bri-visa-infinite", "BRI", "Visa Infinite"),
  CreditCardProduct(
      "danamon-american-express-gold", "Danamon", "American Express Gold"),
  CreditCardProduct(
      "danamon-american-express-green", "Danamon", "American Express Green"),
  CreditCardProduct("danamon-american-express-platinum", "Danamon",
      "American Express Platinum"),
  CreditCardProduct("danamon-business-american-express-gold", "Danamon",
      "Business American Express Gold"),
  CreditCardProduct("danamon-grab", "Danamon", "Grab"),
  CreditCardProduct("danamon-jcb-precious", "Danamon", "JCB Precious"),
  CreditCardProduct(
      "danamon-jcb-precious-treasures", "Danamon", "JCB Precious Treasures"),
  CreditCardProduct(
      "danamon-mastercard-corporate", "Danamon", "Mastercard Corporate"),
  CreditCardProduct(
      "danamon-mastercard-platinum", "Danamon", "Mastercard Platinum"),
  CreditCardProduct("danamon-mastercard-world", "Danamon", "Mastercard World"),
  CreditCardProduct("danamon-mastercard-world-business", "Danamon",
      "Mastercard World Business"),
  CreditCardProduct(
      "danamon-mastercard-world-elite", "Danamon", "Mastercard World Elite"),
  CreditCardProduct("danamon-paylight", "Danamon", "PayLight"),
  CreditCardProduct("danamon-visa-infinite", "Danamon", "Visa Infinite"),
  CreditCardProduct("danamon-visa-platinum", "Danamon", "Visa Platinum"),
  CreditCardProduct("hsbc-premier-mastercard", "HSBC", "Premier Mastercard"),
  CreditCardProduct("hsbc-visa-platinum", "HSBC", "Visa Platinum"),
  CreditCardProduct("hsbc-visa-signature", "HSBC", "Visa Signature"),
  CreditCardProduct(
      "mandiri-bank-sumsel-babel", "Mandiri", "Bank Sumsel Babel"),
  CreditCardProduct("mandiri-buddha-tzu-chi", "Mandiri", "Buddha Tzu Chi"),
  CreditCardProduct("mandiri-buttonscarves", "Mandiri", "Buttonscarves"),
  CreditCardProduct("mandiri-ducati-official-club-indonesia", "Mandiri",
      "Ducati Official Club Indonesia"),
  CreditCardProduct("mandiri-duta-bio-energi", "Mandiri", "Duta Bio Energi"),
  CreditCardProduct("mandiri-fengshui", "Mandiri", "Fengshui"),
  CreditCardProduct("mandiri-golf-platinum", "Mandiri", "Golf Platinum"),
  CreditCardProduct("mandiri-golf-signature", "Mandiri", "Golf Signature"),
  CreditCardProduct(
      "mandiri-hog-indomobil-jakarta", "Mandiri", "HOG Indomobil Jakarta"),
  CreditCardProduct("mandiri-hog-kalimas-solo", "Mandiri", "HOG Kalimas Solo"),
  CreditCardProduct("mandiri-jcb-precious", "Mandiri", "JCB Precious"),
  CreditCardProduct(
      "mandiri-kartu-kredit-indonesia", "Mandiri", "Kartu Kredit Indonesia"),
  CreditCardProduct("mandiri-kartu-kredit-pemerintah-domestik", "Mandiri",
      "Kartu Kredit Pemerintah Domestik"),
  CreditCardProduct("mandiri-kartu-kredit-pemerintah-platinum", "Mandiri",
      "Kartu Kredit Pemerintah Platinum"),
  CreditCardProduct("mandiri-lippo-malls", "Mandiri", "Lippo Malls"),
  CreditCardProduct("mandiri-livin-everyday", "Mandiri", "Livin’ Everyday"),
  CreditCardProduct("mandiri-marriott-bonvoy", "Mandiri", "Marriott Bonvoy"),
  CreditCardProduct("mandiri-mastercard-sme", "Mandiri", "Mastercard SME"),
  CreditCardProduct("mandiri-mypertamina", "Mandiri", "MyPertamina"),
  CreditCardProduct(
      "mandiri-platinum-morarepublic", "Mandiri", "Platinum MoraRepublic"),
  CreditCardProduct("mandiri-plus", "Mandiri", "Plus"),
  CreditCardProduct("mandiri-skyz", "Mandiri", "SKYZ"),
  CreditCardProduct("mandiri-shopee-platinum", "Mandiri", "Shopee Platinum"),
  CreditCardProduct("mandiri-shopee-signature", "Mandiri", "Shopee Signature"),
  CreditCardProduct("mandiri-signature-alumni-kanisius", "Mandiri",
      "Signature Alumni Kanisius"),
  CreditCardProduct("mandiri-signature-alumni-pangudi-luhur", "Mandiri",
      "Signature Alumni Pangudi Luhur"),
  CreditCardProduct("mandiri-traveloka", "Mandiri", "Traveloka"),
  CreditCardProduct(
      "mandiri-visa-corporate-platinum", "Mandiri", "Visa Corporate Platinum"),
  CreditCardProduct("mandiri-visa-platinum", "Mandiri", "Visa Platinum"),
  CreditCardProduct("mandiri-visa-signature", "Mandiri", "Visa Signature"),
  CreditCardProduct("mandiri-world-elite", "Mandiri", "World Elite"),
  CreditCardProduct(
      "mandiri-world-elite-heritage", "Mandiri", "World Elite Heritage"),
  CreditCardProduct("mandiri-world-prioritas", "Mandiri", "World Prioritas"),
  CreditCardProduct("ocbc-90-n", "OCBC", "90°N"),
  CreditCardProduct("ocbc-nyala-platinum-mickey-mouse", "OCBC",
      "Nyala Platinum Mickey Mouse"),
];

final creditCardProductsById = Map<String, CreditCardProduct>.unmodifiable({
  for (final product in creditCardProducts) product.id: product,
});
