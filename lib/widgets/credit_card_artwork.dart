import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/credit_card.dart';
import '../models/credit_card_catalog.dart';
import 'institution_logo.dart';

extension CardDesignPresentation on CardDesign {
  String label(AppLocalizations l10n) =>
      product?.label ??
      (this == CardDesign.emerald
          ? l10n.creditCardEmerald
          : l10n.creditCardSlate);

  CreditCardProduct? get product => creditCardProductsById[id];

  String? get asset => product?.asset;
}

class CreditCardArtwork extends StatelessWidget {
  const CreditCardArtwork(
      {required this.design,
      required this.name,
      this.thumbnail = false,
      super.key});

  final CardDesign design;
  final String name;
  final bool thumbnail;

  @override
  Widget build(BuildContext context) {
    final asset = design.asset;
    return AspectRatio(
      aspectRatio: 1.586,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: asset == null
            ? _placeholder()
            : Image.asset(
                asset,
                cacheWidth: thumbnail ? 192 : null,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
                errorBuilder: (_, __, ___) => _placeholder(),
              ),
      ),
    );
  }

  Widget _placeholder() {
    final colors = design == CardDesign.emerald
        ? const [Color(0xff124b3a), Color(0xff26715b)]
        : const [Color(0xff202838), Color(0xff415470)];
    final bank = Institution.fromName(name, wallet: false);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight),
      ),
      child: Padding(
        padding: EdgeInsets.all(thumbnail ? 3 : 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (bank != null)
              InstitutionLogo(bank,
                  fallback: Icons.credit_card, size: thumbnail ? 15 : 28)
            else
              Icon(Icons.credit_card,
                  color: Colors.white, size: thumbnail ? 14 : 24),
            Icon(Icons.contactless_outlined,
                color: Colors.white70, size: thumbnail ? 12 : 20),
          ],
        ),
      ),
    );
  }
}
