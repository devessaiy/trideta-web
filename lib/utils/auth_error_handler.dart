import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';
import 'package:trideta_v2/widgets/t_widgets.dart';

mixin AuthErrorHandler<T extends StatefulWidget> on State<T> {
  Future<bool> hasInternetConnection() async {
    try {
      final result = await InternetAddress.lookup(
        'google.com',
      ).timeout(const Duration(seconds: 5));
      return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  void _showTriDialog({
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String title,
    required String message,
    required String okLabel,
    VoidCallback? onOk,
    bool showCancel = false,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => TDialog(
        title: title,
        message: message,
        icon: icon,
        iconColor: iconColor,
        iconBackground: iconBg,
        actions: [
          if (showCancel)
            Expanded(
              child: TButton(
                'Cancel',
                secondary: true,
                height: 52,
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          if (showCancel) const SizedBox(width: 10),
          Expanded(
            child: TButton(
              okLabel,
              height: 52,
              onPressed: () {
                Navigator.pop(ctx);
                if (onOk != null) onOk();
              },
            ),
          ),
        ],
      ),
    );
  }

  void showNoInternetDialog({VoidCallback? onRetry}) {
    if (!mounted) return;
    final d = TD.dark(context);
    _showTriDialog(
      icon: Icons.wifi_off_rounded,
      iconColor: TD.danger(d),
      iconBg: TD.red(d),
      title: 'Connection lost',
      message:
          "We couldn't connect to the server. Please check your internet connection and try again.",
      okLabel: onRetry != null ? 'Retry now' : 'OK',
      onOk: onRetry,
      showCancel: onRetry != null,
    );
  }

  void showAuthErrorDialog(String errorMsg, {VoidCallback? onRetry}) {
    if (!mounted) return;
    final errorLower = errorMsg.toLowerCase();

    if (errorLower.contains("socketexception") ||
        errorLower.contains("failed host lookup") ||
        errorLower.contains("clientexception")) {
      showNoInternetDialog(onRetry: onRetry);
      return;
    }

    String title = "Something went wrong";
    String message = "We encountered an unexpected issue. Please try again.";

    if (errorLower.contains("invalid login credentials")) {
      title = "Incorrect details";
      message =
          "The password you entered is wrong, or this email is not registered. Please check your spelling and try again.";
    } else if (errorLower.contains("not confirmed")) {
      title = "Email not verified";
      message =
          "You haven't verified your email address yet. Please check your inbox for the welcome link.";
    } else if (errorLower.contains("rate limit")) {
      title = "Too many attempts";
      message =
          "You've requested too many codes recently. Please wait a moment and try again.";
    } else if (errorLower.contains("token has expired")) {
      title = "Invalid code";
      message =
          "The 6-digit code you entered is incorrect or has expired. Please request a new one.";
    } else if (errorMsg.isNotEmpty) {
      message = errorMsg;
    }

    final d = TD.dark(context);
    _showTriDialog(
      icon: Icons.error_outline_rounded,
      iconColor: TD.danger(d),
      iconBg: TD.red(d),
      title: title,
      message: message,
      okLabel: onRetry != null ? 'Try again' : 'Got it',
      onOk: onRetry,
      showCancel: onRetry != null,
    );
  }

  void showSuccessDialog(String title, String message, {VoidCallback? onOkay}) {
    if (!mounted) return;
    final d = TD.dark(context);
    _showTriDialog(
      icon: Icons.check_rounded,
      iconColor: TD.success(d),
      iconBg: TD.mint(d),
      title: title,
      message: message,
      okLabel: 'Done',
      onOk: onOkay,
    );
  }
}
