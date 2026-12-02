import 'package:flutter/material.dart';

import '../models/account.dart';

enum Institution {
  bca('BCA', 'bca', ['bca', 'bank central asia']),
  blu('blu', 'blu-bca', ['blu', 'bca digital']),
  mandiri('Mandiri', 'mandiri', ['mandiri', 'livin']),
  bri('BRI', 'bri', ['bri', 'bank rakyat indonesia', 'brimo']),
  bni('BNI', 'bni', ['bni', 'bank negara indonesia', 'wondr']),
  bsi('BSI', 'bsi', ['bsi', 'bank syariah indonesia']),
  cimb('CIMB Niaga', 'cimb-niaga', ['cimb', 'niaga', 'octo']),
  permata('Permata', 'permata', ['permata', 'permatabank']),
  ocbc('OCBC', 'ocbc-nisp', ['ocbc', 'ocbc nisp']),
  uob('UOB', 'uob', ['uob', 't digital']),
  mega('Bank Mega', 'mega', ['bank mega', 'mega']),
  seabank('SeaBank', 'seabank', ['seabank', 'sea bank']),
  jago('Jago', 'jago', ['jago']),
  jenius('Jenius', 'jenius', ['jenius']),
  gopay('GoPay', 'gopay', ['gopay', 'go pay'], wallet: true),
  ovo('OVO', 'ovo', ['ovo'], wallet: true),
  dana('DANA', 'dana', ['dana'], wallet: true),
  shopeepay('ShopeePay', 'shopeepay', ['shopeepay', 'shopee pay'],
      wallet: true),
  linkaja('LinkAja', 'linkaja', ['linkaja', 'link aja'], wallet: true);

  const Institution(this.label, this.asset, this.aliases,
      {this.wallet = false});

  final String label;
  final String asset;
  final List<String> aliases;
  final bool wallet;

  static Institution? fromName(String name, {required bool wallet}) {
    final words =
        ' ${name.toLowerCase().replaceAll(RegExp(r'[^a-z]+'), ' ').trim()} ';
    Institution? match;
    var matchLength = 0;
    for (final brand in values.where((brand) => brand.wallet == wallet)) {
      for (final alias in brand.aliases) {
        if (alias.length > matchLength && words.contains(' $alias ')) {
          match = brand;
          matchLength = alias.length;
        }
      }
    }
    return match;
  }

  static Institution? forAccount(Account account) {
    if (account.type == AccountType.cash) return null;
    if (account.institutionId == 'none') return null;
    return values
            .where((brand) => brand.name == account.institutionId)
            .firstOrNull ??
        fromName(account.name, wallet: account.type == AccountType.ewallet);
  }
}

class InstitutionLogo extends StatelessWidget {
  const InstitutionLogo(this.institution,
      {required this.fallback, this.size = 28, super.key});

  final Institution? institution;
  final IconData fallback;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final brand = institution;
    if (brand == null) return Icon(fallback, size: size, color: colors.primary);
    return Container(
      width: size * 1.4,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: colors.outlineVariant),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Image.asset(
        'assets/institutions/${brand.asset}.png',
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => Icon(fallback, size: size * .75),
      ),
    );
  }
}

class AccountLabel extends StatelessWidget {
  const AccountLabel(this.account, {this.label, super.key});

  final Account account;
  final String? label;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          InstitutionLogo(Institution.forAccount(account),
              fallback: account.type.icon, size: 24),
          const SizedBox(width: 8),
          Flexible(
              child:
                  Text(label ?? account.name, overflow: TextOverflow.ellipsis)),
        ],
      );
}
