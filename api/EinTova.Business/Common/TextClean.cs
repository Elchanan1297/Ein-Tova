using System.Text;
using System.Text.RegularExpressions;

namespace EinTova.Business.Common;

/// <summary>
/// ניקוי טקסט חופשי ממוזמנים לפני שמירה (הגשות, הקדשות). התצוגה כבר בטוחה (Angular מציג כטקסט),
/// וזו שכבה נוספת בשרת: תווי בקרה, תווים שהופכים כיוון טקסט, תגיות HTML, ושורות ריקות רבות.
/// משאיר עברית, אימוג'י (כולל ZWJ), RLM/LRM ושורות חדשות.
/// </summary>
internal static partial class TextClean
{
    public static string? Clean(string? text)
    {
        if (text is null) return null;
        var s = text.Replace("\r\n", "\n").Replace('\r', '\n');
        try { s = s.Normalize(NormalizationForm.FormC); } catch (ArgumentException) { /* רצף UTF-16 שבור: מסננים למטה */ }

        var sb = new StringBuilder(s.Length);
        for (var i = 0; i < s.Length; i++)
        {
            var c = s[i];
            if (c == '\n') { sb.Append(c); continue; }
            if (c == '\t') { sb.Append(' '); continue; }
            if (char.IsControl(c)) continue;                                   // C0/C1, כולל NUL
            if (c is >= (char)0x202A and <= (char)0x202E or >= (char)0x2066 and <= (char)0x2069) continue; // הטבעה/היפוך כיוון
            if (c is (char)0xFEFF or (char)0x200B or (char)0x2028 or (char)0x2029) continue; // BOM, רווח אפס, מפרידי שורה
            if (char.IsHighSurrogate(c))
            {
                if (i + 1 < s.Length && char.IsLowSurrogate(s[i + 1])) { sb.Append(c).Append(s[++i]); }
                continue;
            }
            if (char.IsLowSurrogate(c)) continue;                              // חצי תו בודד
            sb.Append(c);
        }

        s = Tags().Replace(sb.ToString(), "");
        s = BlankLines().Replace(s, "\n\n");
        s = s.Trim();
        return s.Length == 0 ? null : s;
    }

    /// <summary>תגיות HTML והערות. לא נוגע ב־"&lt;3" או "a &lt; b"</summary>
    [GeneratedRegex(@"<!--.*?-->|</?[A-Za-z][^<>]*>", RegexOptions.Singleline)]
    private static partial Regex Tags();

    [GeneratedRegex(@"[ ]*\n([ ]*\n){2,}")]
    private static partial Regex BlankLines();
}
