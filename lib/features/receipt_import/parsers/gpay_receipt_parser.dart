import 'package:intl/intl.dart';
import 'package:spendly/features/receipt_import/models/ocr_result.dart';
import 'package:spendly/features/receipt_import/models/parsed_transaction.dart';
import 'package:spendly/features/receipt_import/parsers/receipt_parser.dart';

class GpayReceiptParser implements ReceiptParser {
  @override
  PaymentProviderApp get provider => PaymentProviderApp.gpay;

  static final RegExp _gpayStrongMarkers = RegExp(
    r'(google\s*pay|gpay|google\s*transaction\s*id|upi\s*transaction\s*id|upi\s*reference\s*number|pay\s*again|@ok(axis|icici|sbi|hdfcbank))',
    caseSensitive: false,
  );

  static final RegExp _upiIdRegex = RegExp(
    r'\b[a-zA-Z0-9.\-_]{2,}@[a-zA-Z0-9.\-]{2,}\b',
  );

  static final RegExp _maskedPhoneRegex = RegExp(
    r'(?:\+91[\s\-]*)?(?:[•*xX]{2,}|\d{10}$)',
  );

  static final RegExp _bankAccountRegex = RegExp(
    r'([A-Za-z][A-Za-z \t&]{2,35}\b(?:Bank|SBI|HDFC|ICICI|Axis|Kotak|Paytm|Airtel)\b[^\r\n]{0,20}\d{4}\b)',
    caseSensitive: false,
  );

  static final RegExp _upiTxnLabelRegex = RegExp(
    r'upi\s*(?:transaction\s*id|txn\s*id|reference\s*(?:number|no\.?|id))',
    caseSensitive: false,
  );

  static final RegExp _googleTxnLabelRegex = RegExp(
    r'google\s*transaction\s*id',
    caseSensitive: false,
  );

  static final RegExp _digitsTxnRegex = RegExp(r'\b(\d{10,16})\b');
  static final RegExp _googleTxnCodeRegex = RegExp(r'\b([A-Za-z0-9_-]{8,32})\b');

  @override
  double matchScore(OcrResult ocr) {
    if (ocr.isEmpty) return 0.0;
    final matches = _gpayStrongMarkers.allMatches(ocr.fullText).length;
    if (matches >= 2) return 0.95;
    if (matches == 1) return 0.72;

    final lower = ocr.fullText.toLowerCase();
    final hasPaidOrTo = lower.contains('paid to') ||
        lower.contains('to ') ||
        lower.contains('received from');
    final hasCompletedOrFailed = lower.contains('completed') ||
        lower.contains('failed') ||
        lower.contains('pending');
    final hasCurrency =
        ocr.fullText.contains('₹') || lower.contains('upi');

    if (hasPaidOrTo && hasCompletedOrFailed && hasCurrency) return 0.58;
    return 0.0;
  }

  @override
  ParsedTransaction parse(OcrResult ocr, {DateTime? now}) {
    if (ocr.isEmpty) {
      return const ParsedTransaction(
        provider: PaymentProviderApp.gpay,
        amount: ExtractedAmount.empty(),
        direction: PaymentDirection.unknown,
        status: PaymentStatus.unknown,
        dateUncertain: true,
        overallConfidence: 0.0,
        isReceiptRecognized: false,
      );
    }

    final status = _extractStatus(ocr.fullText);
    final direction = _extractDirection(ocr.fullText);
    final amountResult = _extractAmount(ocr);
    final upiId = _extractUpiId(ocr.fullText, direction);
    final upiTxnId = _extractUpiTransactionId(ocr.lines);
    final googleTxnId = _extractGoogleTransactionId(ocr.lines);
    final bankAccount = _extractBankAccount(ocr.lines);
    final dateResult = _extractDateTime(ocr.fullText, now: now);
    final payee = _extractPayee(ocr.lines, direction);
    final note = _extractPaymentNote(
      ocr.lines,
      amountLine: amountResult.$2,
    );

    final recognized = matchScore(ocr) >= 0.5 ||
        (upiTxnId != null || googleTxnId != null) ||
        (amountResult.$1.value != null &&
            (status != PaymentStatus.unknown ||
                direction != PaymentDirection.unknown));

    var confidence = 0.0;
    if (recognized) {
      confidence += 0.30;
      if (amountResult.$1.value != null) {
        confidence += amountResult.$1.requiresReview ? 0.15 : 0.30;
      }
      if (payee != null && payee.isNotEmpty) confidence += 0.15;
      if (status == PaymentStatus.completed) confidence += 0.10;
      if (!dateResult.$2) confidence += 0.10;
      if (upiTxnId != null || googleTxnId != null) confidence += 0.05;
    }

    return ParsedTransaction(
      provider: PaymentProviderApp.gpay,
      amount: amountResult.$1,
      direction: direction,
      status: status,
      merchantOrPayee: payee,
      upiId: upiId,
      note: note,
      transactionDate: dateResult.$1,
      dateUncertain: dateResult.$2,
      upiTransactionId: upiTxnId,
      providerTransactionId: googleTxnId,
      paymentReferenceId: upiTxnId,
      paymentAccount: bankAccount,
      overallConfidence: confidence.clamp(0.0, 1.0),
      isReceiptRecognized: recognized,
    );
  }

  PaymentStatus _extractStatus(String text) {
    final lower = text.toLowerCase();
    if (RegExp(r'\b(failed|declined|unsuccessful|cancelled|canceled|timed\s*out)\b')
        .hasMatch(lower)) {
      return PaymentStatus.failed;
    }
    if (RegExp(r'\b(pending|processing|in\s*progress|waiting)\b')
        .hasMatch(lower)) {
      return PaymentStatus.pending;
    }
    if (RegExp(r'\b(completed|payment\s*successful|paid|success)\b')
        .hasMatch(lower)) {
      return PaymentStatus.completed;
    }
    return PaymentStatus.unknown;
  }

  PaymentDirection _extractDirection(String text) {
    final lower = text.toLowerCase();
    if (RegExp(r'\b(received\s+from|money\s+received|credited\s+to)\b')
        .hasMatch(lower)) {
      return PaymentDirection.incomingIncome;
    }
    if (RegExp(r'\brefund(?:ed)?\b').hasMatch(lower)) {
      return PaymentDirection.refund;
    }
    if (RegExp(r'\bself[\s\-]*transfer\b').hasMatch(lower)) {
      return PaymentDirection.selfTransfer;
    }
    if (RegExp(r'\b(paid\s+to|payment\s+to|sent\s+to|pay\s+again)\b')
            .hasMatch(lower) ||
        RegExp(r'^\s*to\s+[A-Za-z]', caseSensitive: false, multiLine: true)
            .hasMatch(text)) {
      return PaymentDirection.outgoingExpense;
    }
    return PaymentDirection.unknown;
  }

  /// Multi-stage amount extraction engine using bounding-box height,
  /// vertical position, keyword context, and explicit currency ambiguity checks.
  /// Never blindly strips leading digits (e.g., never turns "2250" into "250").
  (ExtractedAmount, OcrLine?) _extractAmount(OcrResult ocr) {
    if (ocr.lines.isEmpty) {
      return (const ExtractedAmount.empty(), null);
    }

    double maxLineHeight = 0.0;
    for (final line in ocr.lines) {
      if (line.normalizedHeight > maxLineHeight) {
        maxLineHeight = line.normalizedHeight;
      }
    }
    if (maxLineHeight <= 0) maxLineHeight = 0.05;

    final candidates = <_AmountCandidate>[];

    // Match explicit currency-prefixed, corrupted-prefix, or standalone amounts
    // Require at least one comma group in the formatted branch so 4+ digit
    // plain numbers like "2250" are not truncated to 3 digits ("225").
    final candidateRegex = RegExp(
      r'((?:₹|Rs\.?|INR|[¥?tFR])?\s*(?:\d{1,3}(?:,\d{2,3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?))',
      caseSensitive: false,
    );

    for (var i = 0; i < ocr.lines.length; i++) {
      final line = ocr.lines[i];
      final text = line.text.trim();
      if (text.isEmpty) continue;

      final lower = text.toLowerCase();
      // Exclude obvious non-amount lines
      if (lower.contains('+91') ||
          _maskedPhoneRegex.hasMatch(text) ||
          _upiTxnLabelRegex.hasMatch(lower) ||
          _googleTxnLabelRegex.hasMatch(lower) ||
          lower.contains('@')) {
        continue;
      }
      // Exclude date/time lines
      if (RegExp(
        r'\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\b.*\b20\d{2}\b',
        caseSensitive: false,
      ).hasMatch(text)) {
        continue;
      }
      if (RegExp(r'\b\d{1,2}:\d{2}\s*(?:am|pm)\b', caseSensitive: false)
          .hasMatch(text)) {
        continue;
      }
      // Exclude masked bank lines like "State Bank of India 5346" or "•••• 1234"
      if (RegExp(r'(?:[•*xX]{2,}|bank\s+of|bank\b)', caseSensitive: false)
              .hasMatch(text) &&
          !text.contains('₹') &&
          !RegExp(r'\b(?:rs\.?|inr)\b', caseSensitive: false).hasMatch(text)) {
        continue;
      }

      for (final match in candidateRegex.allMatches(text)) {
        final rawToken = match.group(0)?.trim() ?? '';
        if (rawToken.isEmpty) continue;

        final digitsOnly = rawToken.replaceAll(RegExp(r'[^\d.]'), '');
        if (digitsOnly.isEmpty) continue;

        final integerPart = digitsOnly.split('.').first;
        // Reject 10+ digit IDs/phone numbers unless explicitly prefixed with currency
        final hasExplicitCurrency = RegExp(
          r'^(?:₹|Rs\.?|INR)\s*',
          caseSensitive: false,
        ).hasMatch(rawToken);
        final hasCorruptedCurrencyPrefix =
            RegExp(r'^[¥?tFR]\s*\d').hasMatch(rawToken);

        if (!hasExplicitCurrency && integerPart.length >= 9) {
          continue;
        }
        // Reject 4-digit standalone year like 2026 / 2027 without currency
        if (!hasExplicitCurrency &&
            !hasCorruptedCurrencyPrefix &&
            RegExp(r'^20[2-3]\d$').hasMatch(integerPart)) {
          continue;
        }

        final parsedVal = double.tryParse(digitsOnly);
        if (parsedVal == null || parsedVal <= 0 || parsedVal > 10000000) {
          continue;
        }

        var score = 0.0;
        final heightRatio = (line.normalizedHeight / maxLineHeight).clamp(0.0, 1.0);
        score += heightRatio * 0.45;

        // Hero amount in GPay sits in upper-middle band (0.08..0.55)
        if (line.normalizedTop >= 0.08 && line.normalizedTop <= 0.55) {
          score += 0.20;
        }

        if (hasExplicitCurrency) {
          score += 0.25;
        } else if (hasCorruptedCurrencyPrefix) {
          score += 0.12;
        }

        // Check nearby lines for context keywords
        final prevText = i > 0 ? ocr.lines[i - 1].text.toLowerCase() : '';
        final nextText =
            i + 1 < ocr.lines.length ? ocr.lines[i + 1].text.toLowerCase() : '';
        final contextBlob = '$prevText $lower $nextText';
        if (RegExp(
          r'\b(paid|to|amount|total|payment|completed|pay\s*again|received)\b',
        ).hasMatch(contextBlob)) {
          score += 0.10;
        }

        // Standalone hero line bonus
        if (text == rawToken) {
          score += 0.05;
        }

        candidates.add(
          _AmountCandidate(
            value: parsedVal,
            rawText: rawToken,
            line: line,
            score: score,
            hasExplicitCurrency: hasExplicitCurrency,
            hasCorruptedPrefix: hasCorruptedCurrencyPrefix,
            heightRatio: heightRatio,
          ),
        );
      }
    }

    if (candidates.isEmpty) {
      return (const ExtractedAmount.empty(), null);
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));
    final best = candidates.first;

    // Cross-check if another explicit-currency line strongly disagrees with best
    final conflictingExplicit = candidates.any(
      (c) =>
          c != best &&
          c.hasExplicitCurrency &&
          (c.value - best.value).abs() > 0.01 &&
          c.score >= best.score * 0.75,
    );

    bool requiresReview = false;
    String? ambiguityReason;

    if (best.hasCorruptedPrefix) {
      requiresReview = true;
      ambiguityReason =
          'Currency symbol may have been misread (OCR saw "${best.rawText}"). Please verify the amount.';
    } else if (!best.hasExplicitCurrency) {
      requiresReview = true;
      ambiguityReason =
          'No currency symbol detected next to "${best.rawText}" (₹ could have been missed or misread). Please verify the amount.';
    } else if (conflictingExplicit) {
      requiresReview = true;
      ambiguityReason =
          'Multiple differing amounts found on receipt. Please verify "${best.rawText}".';
    }

    final confidence = requiresReview
        ? (best.score * 0.65).clamp(0.25, 0.74)
        : best.score.clamp(0.75, 0.99);

    return (
      ExtractedAmount(
        value: double.parse(best.value.toStringAsFixed(2)),
        rawText: best.rawText,
        confidence: confidence,
        requiresReview: requiresReview,
        currency: 'INR',
        ambiguityReason: ambiguityReason,
      ),
      best.line,
    );
  }

  String? _extractPayee(List<OcrLine> lines, PaymentDirection direction) {
    // 1. Prefer header line near top: "To <Name>", "Paid to <Name>", "Received from <Name>"
    final headerRegex = direction == PaymentDirection.incomingIncome
        ? RegExp(r'^(?:from|received\s+from)\s+(.+)$', caseSensitive: false)
        : RegExp(r'^(?:paid\s+to|payment\s+to|sent\s+to|to)\s+(.+)$',
            caseSensitive: false);

    for (final line in lines) {
      if (line.normalizedTop > 0.45) break;
      final m = headerRegex.firstMatch(line.text);
      if (m != null) {
        final cleaned = _cleanPayeeName(m.group(1)!);
        if (cleaned != null) return cleaned;
      }
    }

    // 2. Fallback to details section: "To: <NAME>" or "Banking name: <NAME>"
    final detailsRegex = direction == PaymentDirection.incomingIncome
        ? RegExp(r'^from\s*:\s*(.+)$', caseSensitive: false)
        : RegExp(r'^(?:to|banking\s+name)\s*:\s*(.+)$', caseSensitive: false);

    for (var i = 0; i < lines.length; i++) {
      final lineText = lines[i].text;
      final m = detailsRegex.firstMatch(lineText);
      if (m != null) {
        var candidate = m.group(1)!.trim();
        // Strip trailing parenthesized bank name e.g. "(State Bank of India)"
        candidate = candidate.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '').trim();
        final cleaned = _cleanPayeeName(candidate);
        if (cleaned != null) return cleaned;
      } else if (RegExp(r'^(?:to|banking\s+name)\s*:?\s*$', caseSensitive: false)
              .hasMatch(lineText) &&
          i + 1 < lines.length) {
        final cleaned = _cleanPayeeName(lines[i + 1].text);
        if (cleaned != null) return cleaned;
      }
    }

    return null;
  }

  String? _cleanPayeeName(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    if (s.contains('@') || _maskedPhoneRegex.hasMatch(s)) return null;
    if (RegExp(r'^(google\s*pay|upi|pay\s*again)$', caseSensitive: false)
        .hasMatch(s)) {
      return null;
    }
    s = s.replaceAll(RegExp(r'[<>]'), '').trim();
    if (s.length < 2) return null;
    return s;
  }

  String? _extractPaymentNote(List<OcrLine> lines, {OcrLine? amountLine}) {
    if (amountLine == null) return null;
    final amountBottom = amountLine.boundingBox.bottom;

    for (final line in lines) {
      if (line.boundingBox.top <= amountBottom) continue;
      if (line.normalizedTop > 0.60) break;

      final t = line.text.trim();
      final lower = t.toLowerCase();
      if (t.isEmpty || t.length > 60) continue;
      if (RegExp(
        r'^(pay\s*again|completed|failed|pending|split\s*expense|check\s*balance|got\s*a\s*question|having\s*issues)',
        caseSensitive: false,
      ).hasMatch(lower)) {
        // Stop scanning once we hit the action/status section
        if (lower.contains('pay again') ||
            lower.contains('completed') ||
            lower.contains('failed') ||
            lower.contains('pending')) {
          break;
        }
        continue;
      }
      if (t.contains('₹') ||
          RegExp(r'^\d+(?:\.\d+)?$').hasMatch(t) ||
          RegExp(r'\b20\d{2}\b').hasMatch(t) ||
          _bankAccountRegex.hasMatch(t)) {
        continue;
      }
      return t.replaceAll(RegExp(r'[<>]'), '').trim();
    }
    return null;
  }

  String? _extractUpiId(String text, PaymentDirection direction) {
    final matches = _upiIdRegex.allMatches(text).map((m) => m.group(0)!).toList();
    if (matches.isEmpty) return null;
    // In GPay details, first UPI ID under "To:" is payee, second under "From:" is sender.
    if (direction == PaymentDirection.incomingIncome && matches.length > 1) {
      return matches[1];
    }
    return matches.first;
  }

  String? _extractUpiTransactionId(List<OcrLine> lines) {
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].text;
      if (_upiTxnLabelRegex.hasMatch(line)) {
        final sameLineMatch = _digitsTxnRegex.firstMatch(line);
        if (sameLineMatch != null) return sameLineMatch.group(1);
        if (i + 1 < lines.length) {
          final nextLineMatch = _digitsTxnRegex.firstMatch(lines[i + 1].text);
          if (nextLineMatch != null) return nextLineMatch.group(1);
        }
      }
    }
    return null;
  }

  String? _extractGoogleTransactionId(List<OcrLine> lines) {
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].text;
      if (_googleTxnLabelRegex.hasMatch(line)) {
        final afterColon = line.split(':').length > 1
            ? line.split(':').sublist(1).join(':').trim()
            : '';
        if (afterColon.isNotEmpty) {
          final m = _googleTxnCodeRegex.firstMatch(afterColon);
          if (m != null) return m.group(1);
        }
        if (i + 1 < lines.length) {
          final next = lines[i + 1].text.trim();
          final m = _googleTxnCodeRegex.firstMatch(next);
          if (m != null) return m.group(1);
        }
      }
    }
    return null;
  }

  String? _extractBankAccount(List<OcrLine> lines) {
    for (final line in lines) {
      final m = _bankAccountRegex.firstMatch(line.text);
      if (m != null) {
        return m.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim();
      }
    }
    return null;
  }

  (DateTime?, bool) _extractDateTime(String text, {DateTime? now}) {
    final refNow = now ?? DateTime.now();

    // 1. Standard GPay date/time: "31 Dec 2026, 10:24 pm" / "2 Jan 2027 at 11:45 AM"
    final fullDateTimeRegex = RegExp(
      r'\b(\d{1,2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*\s+(20\d{2})(?:[\s,]+(?:at\s+)?(\d{1,2}):(\d{2})\s*(am|pm)?)?\b',
      caseSensitive: false,
    );
    final m = fullDateTimeRegex.firstMatch(text);
    if (m != null) {
      final day = int.tryParse(m.group(1)!);
      final monthStr = _normalizeMonth(m.group(2)!);
      final year = int.tryParse(m.group(3)!);
      if (day != null && monthStr != null && year != null) {
        int hour = 12;
        int minute = 0;
        if (m.group(4) != null && m.group(5) != null) {
          hour = int.tryParse(m.group(4)!) ?? 12;
          minute = int.tryParse(m.group(5)!) ?? 0;
          final amPm = m.group(6)?.toLowerCase();
          if (amPm == 'pm' && hour < 12) hour += 12;
          if (amPm == 'am' && hour == 12) hour = 0;
        }
        try {
          final dt = DateTime(year, monthStr, day, hour, minute);
          return (dt, false);
        } catch (_) {}
      }
    }

    // 2. Relative "Today, 10:15 am" / "Yesterday, 9:00 pm"
    final relRegex = RegExp(
      r'\b(today|yesterday)(?:[\s,]+(?:at\s+)?(\d{1,2}):(\d{2})\s*(am|pm)?)?\b',
      caseSensitive: false,
    );
    final rm = relRegex.firstMatch(text);
    if (rm != null) {
      final isYesterday = rm.group(1)!.toLowerCase() == 'yesterday';
      final base = isYesterday
          ? refNow.subtract(const Duration(days: 1))
          : refNow;
      int hour = base.hour;
      int minute = base.minute;
      if (rm.group(2) != null && rm.group(3) != null) {
        hour = int.tryParse(rm.group(2)!) ?? hour;
        minute = int.tryParse(rm.group(3)!) ?? minute;
        final amPm = rm.group(4)?.toLowerCase();
        if (amPm == 'pm' && hour < 12) hour += 12;
        if (amPm == 'am' && hour == 12) hour = 0;
      }
      return (DateTime(base.year, base.month, base.day, hour, minute), false);
    }

    // 3. Numeric dd/MM/yyyy or dd-MM-yyyy
    final numericRegex = RegExp(r'\b(\d{1,2})[/\-](\d{1,2})[/\-](20\d{2})\b');
    final nm = numericRegex.firstMatch(text);
    if (nm != null) {
      try {
        final d = DateFormat('d/M/yyyy').parseStrict(
          '${nm.group(1)}/${nm.group(2)}/${nm.group(3)}',
        );
        return (d, false);
      } catch (_) {}
    }

    // Never silently default to DateTime.now() without flagging uncertainty
    return (null, true);
  }

  int? _normalizeMonth(String raw) {
    final key = raw.toLowerCase().substring(0, 3);
    const months = {
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
    };
    return months[key];
  }
}

class _AmountCandidate {
  final double value;
  final String rawText;
  final OcrLine line;
  final double score;
  final bool hasExplicitCurrency;
  final bool hasCorruptedPrefix;
  final double heightRatio;

  _AmountCandidate({
    required this.value,
    required this.rawText,
    required this.line,
    required this.score,
    required this.hasExplicitCurrency,
    required this.hasCorruptedPrefix,
    required this.heightRatio,
  });
}
