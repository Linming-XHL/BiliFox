import 'package:bilifox/models/login/model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'new captcha clears both v3 and v4 proof but preserves request token',
    () {
      final data = CaptchaDataModel(
        token: 'new-registration-token',
        geetest: const GeetestData(challenge: 'old-challenge', gt: 'old-gt'),
        validate: 'old-validate',
        seccode: 'old-seccode',
        lotNumber: 'old-lot',
        captchaOutput: 'old-output',
        passToken: 'old-pass',
        genTime: 'old-time',
      );
      data.resetValidation();
      expect(data.token, 'new-registration-token');
      expect(data.geetest, isNull);
      expect(data.validate, isNull);
      expect(data.seccode, isNull);
      expect(data.lotNumber, isNull);
      expect(data.captchaOutput, isNull);
      expect(data.passToken, isNull);
      expect(data.genTime, isNull);
    },
  );
}
