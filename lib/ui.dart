import 'package:flutter/material.dart';

const ink = Color(0xFF111111);
const grey = Color(0xFF757575);
const line = Color(0xFFE2E2E2);
const soft = Color(0xFFF3F3F3);

const titleStyle = TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: ink);
const mutedStyle = TextStyle(color: grey, fontSize: 13);
const boldStyle = TextStyle(fontWeight: FontWeight.w600, color: ink);

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Colors.black,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  ).copyWith(
    surface: Colors.white,
    primary: ink,
    onPrimary: Colors.white,
    outline: line,
    secondaryContainer: soft,
    surfaceTint: Colors.transparent,
  );
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: line),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: const BorderSide(color: ink)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ink,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(0, 48),
        side: const BorderSide(color: line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: ink)),
    chipTheme: const ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: soft,
      side: BorderSide(color: line),
      shape: StadiumBorder(),
      showCheckmark: false,
      labelStyle: TextStyle(color: ink, fontSize: 13),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: soft,
      elevation: 0,
      height: 64,
      surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, color: ink)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(ink),
        side: const WidgetStatePropertyAll(BorderSide(color: line)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? soft : Colors.white,
        ),
      ),
    ),
    dividerTheme: const DividerThemeData(color: line, space: 1, thickness: 1),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: ink),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ink,
      contentTextStyle: TextStyle(color: Colors.white),
    ),
  );
}

void notify(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String money(double value) => '\$${value.toStringAsFixed(0)}/mo';

String fmtDate(DateTime d) => '${d.month}/${d.day}/${d.year}';

String fmtDateTime(DateTime d) {
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final minute = d.minute.toString().padLeft(2, '0');
  return '${fmtDate(d)} $hour:$minute ${d.hour >= 12 ? 'PM' : 'AM'}';
}

class Empty extends StatelessWidget {
  const Empty(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(child: Text(text, textAlign: TextAlign.center, style: mutedStyle)),
      );
}

class Failure extends StatelessWidget {
  const Failure({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Could not load data', style: boldStyle),
            const SizedBox(height: 6),
            Text('$error', maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: mutedStyle),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      );
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: ink)),
      );
}

class Photo extends StatelessWidget {
  const Photo(this.url, {super.key});

  final String url;

  @override
  Widget build(BuildContext context) {
    final blank = Container(
      color: soft,
      alignment: Alignment.center,
      child: const Icon(Icons.home_outlined, color: grey),
    );
    if (url.isEmpty) return blank;
    return Image.network(
      url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, __, ___) => blank,
    );
  }
}

class Stars extends StatelessWidget {
  const Stars(this.rating, {super.key, this.size = 16, this.onChanged});

  final int rating;
  final double size;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(5, (i) {
          final star = Icon(i < rating ? Icons.star : Icons.star_border, size: size, color: ink);
          if (onChanged == null) return star;
          return GestureDetector(onTap: () => onChanged!(i + 1), child: star);
        }),
      );
}
