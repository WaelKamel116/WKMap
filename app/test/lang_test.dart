import 'package:cairo_nav/l10n/lang.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => Lang.notifier.value = false);

  test('English by default, Arabic when chosen, placeholders filled', () {
    Lang.notifier.value = false;
    expect(tr('Where to?'), 'Where to?');
    expect(tr('Speed camera in {d}', {'d': fmtDist(350)}), 'Speed camera in 350 m');
    Lang.notifier.value = true;
    expect(tr('Where to?'), 'إلى أين؟');
    expect(tr('Speed camera in {d}', {'d': fmtDist(1240)}), 'كاميرا سرعة بعد 1.2 كم');
    expect(fmtMin(3900), '1 س 5 د');
    expect(tr('Not translated yet'), 'Not translated yet');
  });

  test('Arabic turn instructions', () {
    expect(arabicInstruction('right', 'شارع مكرم عبيد'), 'انعطف يميناً إلى شارع مكرم عبيد');
    expect(arabicInstruction('roundabout', '', exit: 2), 'في الدوران، اخرج من المخرج رقم 2');
    expect(arabicInstruction('straight', ''), 'استمر للأمام');
  });
}
