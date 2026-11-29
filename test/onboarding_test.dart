import 'package:flutter_test/flutter_test.dart';
import 'package:matter_koppel/src/pairing/onboarding.dart';

void main() {
  test('a QR payload names vendor, product and the full discriminator', () {
    // The well-known test payload: vendor 0xFFF1, product 0x8000, discriminator 3840.
    final payload = parseOnboardingCode('MT:Y.K9042C00KA0648G00')!;
    expect(payload.vendorId, 0xFFF1);
    expect(payload.productId, 0x8000);
    expect(payload.discriminator, 3840);
    expect(payload.shortDiscriminator, false);
    expect(payload.matchesDiscriminator(3840), true);
    expect(payload.matchesDiscriminator(3841), false);

    expect(parseOnboardingCode('MT:Y.K9042C00KA0648G00*Y.K9042C00KA0648G00')!.productId, 0x8000);
    expect(parseOnboardingCode('MT:Y.K9042C00KA0648G0!'), isNull);
    expect(parseOnboardingCode('MT:Y.K9042C00KA06'), isNull);
  });

  test('a manual code names the short discriminator, and the ids only when long', () {
    final short = parseOnboardingCode('34970112332')!;
    expect(short.discriminator, 15);
    expect(short.shortDiscriminator, true);
    expect(short.vendorId, isNull);
    expect(short.productId, isNull);
    expect(short.matchesDiscriminator(3840), true);
    expect(short.matchesDiscriminator(1047), false);

    final long = parseOnboardingCode('749701123365521327680')!;
    expect(long.discriminator, 15);
    expect(long.vendorId, 65521);
    expect(long.productId, 32768);

    expect(parseOnboardingCode('1234'), isNull);
  });

  test('an advertisement is read from its service data', () {
    final advertisement = parseMatterAdvertisement([0, 0x17, 0x04, 0x5D, 0x13, 178, 0, 0])!;
    expect(advertisement.discriminator, 1047);
    expect(advertisement.vendorId, 0x135D);
    expect(advertisement.productId, 178);
    expect(parseMatterAdvertisement([0, 0x17, 0x04]), isNull);
    expect(parseMatterAdvertisement([1, 0x17, 0x04, 0x5D, 0x13, 178, 0, 0]), isNull);
  });

  test('a mismatch needs the same discriminator and two ids that differ', () {
    const payload = OnboardingPayload(
      discriminator: 1047,
      shortDiscriminator: false,
      vendorId: 0x135D,
      productId: 161,
    );
    final mismatch = identityMismatch(payload, (
      discriminator: 1047,
      vendorId: 0x135D,
      productId: 178,
    ), 'Nuki')!;
    expect(mismatch.device, 'Nuki');
    expect(mismatch.advertised, '135D:00B2');
    expect(mismatch.expected, '135D:00A1');

    MatterAdvertisement advertised({int discriminator = 1047, int? product = 161}) =>
        (discriminator: discriminator, vendorId: 0x135D, productId: product);
    expect(identityMismatch(payload, advertised(), 'Nuki'), isNull);
    // Another device, or one that does not say what it is.
    expect(identityMismatch(payload, advertised(discriminator: 1, product: 178), 'Nuki'), isNull);
    expect(identityMismatch(payload, advertised(product: null), 'Nuki'), isNull);
    // A code without ids cannot contradict anything.
    const bare = OnboardingPayload(discriminator: 4, shortDiscriminator: true);
    expect(identityMismatch(bare, advertised(product: 178), 'Nuki'), isNull);
  });
}
