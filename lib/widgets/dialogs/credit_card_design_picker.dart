import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../models/credit_card.dart';
import '../../models/credit_card_catalog.dart';
import '../credit_card_artwork.dart';

Future<CardDesign?> showCardDesignPicker(
        BuildContext context, CardDesign selected) =>
    showDialog<CardDesign>(
        context: context, builder: (_) => _CardDesignPicker(selected));

class _CardDesignPicker extends StatefulWidget {
  const _CardDesignPicker(this.selected);
  final CardDesign selected;

  @override
  State<_CardDesignPicker> createState() => _CardDesignPickerState();
}

class _CardDesignPickerState extends State<_CardDesignPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final terms = _query.toLowerCase().trim().split(RegExp(r'\s+'));
    final designs = [
      CardDesign.slate,
      CardDesign.emerald,
      for (final product in creditCardProducts) CardDesign(product.id),
    ].where((design) {
      final text = '${design.label(l10n)} ${design.product?.issuer ?? ''}'
          .toLowerCase()
          .replaceAll('°', '');
      return terms.every(text.contains);
    }).toList();
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: SizedBox(
        width: 480,
        height: math.min(620, MediaQuery.sizeOf(context).height * .78),
        child: Column(
          children: [
            ListTile(
              title: Text(l10n.creditCardDesign,
                  style: Theme.of(context).textTheme.titleLarge),
              trailing: const CloseButton(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                decoration: InputDecoration(
                  labelText: l10n.creditCardSearch,
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.replaceAll('°', '')),
              ),
            ),
            Expanded(
              child: designs.isEmpty
                  ? Center(
                      child: Text(l10n.creditCardNoResults,
                          textAlign: TextAlign.center))
                  : Scrollbar(
                      child: ListView.builder(
                        itemCount: designs.length,
                        itemBuilder: (context, index) {
                          final design = designs[index];
                          final product = design.product;
                          return ListTile(
                            leading: SizedBox(
                                width: 55,
                                child: CreditCardArtwork(
                                    design: design, name: '', thumbnail: true)),
                            title: Text(product?.name ?? design.label(l10n)),
                            subtitle:
                                product == null ? null : Text(product.issuer),
                            trailing: widget.selected == design
                                ? const Icon(Icons.check)
                                : null,
                            selected: widget.selected == design,
                            onTap: () => Navigator.pop(context, design),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
