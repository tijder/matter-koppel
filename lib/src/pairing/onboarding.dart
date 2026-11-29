/// What a pairing code and a Matter BLE advertisement say about the device,
/// to explain why a server passes over a device that is plainly there.
library;

import 'dart:typed_data';

/// The part of a pairing code that a commissioner matches against advertisements.
class OnboardingPayload {
  const OnboardingPayload({
    required this.discriminator,
    required this.shortDiscriminator,
    this.vendorId,
    this.productId,
  });

  /// 12 bits, or only the upper 4 of them when [shortDiscriminator] is set.
  final int discriminator;
  final bool shortDiscriminator;

  /// Null when the code does not name one (an 11-digit code, or the value 0).
  final int? vendorId;
  final int? productId;

  bool matchesDiscriminator(int advertised) =>
      shortDiscriminator ? advertised >> 8 == discriminator : advertised == discriminator;
}

const _base38 = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-.';

/// Reads a code as [normalizePairingCode] returns it; null when it cannot be read.
///
/// No check digit is verified: the server judges the code, this only looks at it.
OnboardingPayload? parseOnboardingCode(String code) {
  if (code.startsWith('MT:')) {
    // A QR code may chain several payloads with '*'; the first one is enough.
    final bytes = _decodeBase38(code.substring(3).split('*').first);
    if (bytes == null || bytes.length < 11) return null;
    // Packed from the least significant bit: version 3, vendor 16, product 16,
    // custom flow 2, discovery capabilities 8, discriminator 12, passcode 27.
    int bits(int offset, int count) {
      var value = 0;
      for (var i = 0; i < count; i++) {
        final bit = offset + i;
        value |= ((bytes[bit >> 3] >> (bit & 7)) & 1) << i;
      }
      return value;
    }

    return OnboardingPayload(
      vendorId: _named(bits(3, 16)),
      productId: _named(bits(19, 16)),
      discriminator: bits(45, 12),
      shortDiscriminator: false,
    );
  }

  if (!RegExp(r'^\d+$').hasMatch(code) || (code.length != 11 && code.length != 21)) return null;
  // Digit 1 holds the upper two discriminator bits (and a flag for the long
  // form), digits 2-6 the lower two in bits 14-15.
  final first = int.parse(code[0]);
  final discriminator = ((first & 3) << 2) | (int.parse(code.substring(1, 6)) >> 14);
  final long = code.length == 21;
  return OnboardingPayload(
    vendorId: long ? _named(int.parse(code.substring(10, 15))) : null,
    productId: long ? _named(int.parse(code.substring(15, 20))) : null,
    discriminator: discriminator,
    shortDiscriminator: true,
  );
}

/// Zero means "not given", in codes as well as in advertisements.
int? _named(int id) => id == 0 ? null : id;

/// Five characters carry three bytes, four carry two and two carry one, each
/// group little-endian with its first character least significant.
Uint8List? _decodeBase38(String text) {
  final bytes = BytesBuilder();
  for (var start = 0; start < text.length; start += 5) {
    final end = start + 5 > text.length ? text.length : start + 5;
    final count = switch (end - start) {
      5 => 3,
      4 => 2,
      2 => 1,
      _ => 0,
    };
    if (count == 0) return null;
    var value = 0;
    for (var i = end - 1; i >= start; i--) {
      final digit = _base38.indexOf(text[i].toUpperCase());
      if (digit < 0) return null;
      value = value * 38 + digit;
    }
    for (var i = 0; i < count; i++) {
      bytes.addByte(value & 0xFF);
      value >>= 8;
    }
  }
  return bytes.toBytes();
}

typedef MatterAdvertisement = ({int discriminator, int? vendorId, int? productId});

/// Reads the service data a commissionable device advertises under `0xFFF6`:
/// opcode, discriminator (12 bits, with the version above it), vendor, product.
MatterAdvertisement? parseMatterAdvertisement(List<int> data) {
  if (data.length < 7 || data[0] != 0) return null;
  return (
    discriminator: (data[1] | (data[2] << 8)) & 0xFFF,
    vendorId: _named(data[3] | (data[4] << 8)),
    productId: _named(data[5] | (data[6] << 8)),
  );
}

/// A device that answers to the code's discriminator under another identity.
class IdentityMismatch {
  const IdentityMismatch({required this.device, required this.advertised, required this.expected});

  final String device;

  /// `vendor:product` in hex, as Matter tools print it; `----` for an id not given.
  final String advertised;
  final String expected;
}

String _identity(int? vendorId, int? productId) {
  String hex(int? id) => id == null ? '----' : id.toRadixString(16).toUpperCase().padLeft(4, '0');
  return '${hex(vendorId)}:${hex(productId)}';
}

/// Null unless [advertisement] is the device the code points at and names
/// another vendor or product than the code does. A matter.js server passes such
/// a device over without telling its client, and searches on until it times out.
IdentityMismatch? identityMismatch(
  OnboardingPayload payload,
  MatterAdvertisement advertisement,
  String device,
) {
  if (!payload.matchesDiscriminator(advertisement.discriminator)) return null;
  bool differs(int? expected, int? advertised) =>
      expected != null && advertised != null && expected != advertised;
  if (!differs(payload.vendorId, advertisement.vendorId) &&
      !differs(payload.productId, advertisement.productId)) {
    return null;
  }
  return IdentityMismatch(
    device: device,
    advertised: _identity(advertisement.vendorId, advertisement.productId),
    expected: _identity(payload.vendorId, payload.productId),
  );
}
