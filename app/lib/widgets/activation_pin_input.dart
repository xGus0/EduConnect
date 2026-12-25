import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One accessible OTP editor, with four purely decorative digit slots.
class ActivationPinInput extends StatefulWidget {
  const ActivationPinInput(
      {super.key, required this.controller, this.enabled = true});
  final TextEditingController controller;
  final bool enabled;

  @override
  State<ActivationPinInput> createState() => _ActivationPinInputState();
}

class _ActivationPinInputState extends State<ActivationPinInput> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final height = MediaQuery.textScalerOf(context).scale(28) + 32;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, _focus]),
      builder: (context, _) {
        final text = widget.controller.text;
        final selection = widget.controller.selection;
        final active =
            (selection.isValid ? selection.extentOffset : text.length)
                .clamp(0, 3);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
                child: Text('Código de verificação',
                    style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface))),
            const SizedBox(height: 12),
            Stack(children: [
              ExcludeSemantics(
                  child: Row(
                      children: List.generate(4, (i) {
                final focused =
                    widget.enabled && _focus.hasFocus && i == active;
                return Expanded(
                    child: Padding(
                  padding: EdgeInsets.only(right: i == 3 ? 0 : 12),
                  child: Container(
                    key: ValueKey('activation-pin-slot-$i'),
                    height: height,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: !widget.enabled
                          ? colors.surfaceContainerHighest
                          : focused
                              ? colors.primaryContainer
                              : colors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: focused ? colors.primary : colors.outline,
                          width: focused ? 2 : 1),
                    ),
                    child: Text(i < text.length ? text[i] : '',
                        style: TextStyle(
                            fontFamily: 'PlusJakartaSans',
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: widget.enabled
                                ? colors.onSurface
                                : colors.onSurfaceVariant)),
                  ),
                ));
              }))),
              Positioned.fill(
                  child: Semantics(
                label: 'Código de verificação',
                hint: 'Código de 4 dígitos',
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  enabled: widget.enabled,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  showCursor: false,
                  style:
                      const TextStyle(color: Colors.transparent, fontSize: 28),
                  cursorColor: colors.primary,
                  decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.zero),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4)
                  ],
                ),
              )),
            ]),
            const SizedBox(height: 8),
            ExcludeSemantics(
                child: Text('Código de 4 dígitos',
                    style: TextStyle(
                        fontFamily: 'PlusJakartaSans',
                        fontSize: 12,
                        color: colors.onSurfaceVariant))),
          ],
        );
      },
    );
  }
}
