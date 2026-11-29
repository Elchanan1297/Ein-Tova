using System.Security.Claims;
using System.Text;
using EinTova.Infrastructure.Options;
using Microsoft.Extensions.Options;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

namespace EinTova.Business.Auth;

/// <summary>
/// טוקנים: מוזמן (gid, 7 ימים) ומנהל (role=admin, 12 שעות).
/// אותו מפתח משמש לאימות ב־JwtBearer, ומפתח נגזר ממנו חותם את כתובות התמונות.
/// </summary>
public sealed class TokenService(IOptions<JwtOptions> options)
{
    public const string GuestClaim = "gid";
    public const string RoleClaim = "role";
    public const string AdminRole = "admin";
    /// <summary>שם המנהל (מהכניסה). הסיסמה אחת לכולם; השם משמש לנעילת פריטים ול־AdminAudit</summary>
    public const string AdminNameClaim = "aname";
    public const string DefaultAdminName = "מנהל";

    public SymmetricSecurityKey SigningKey { get; } = new(Encoding.UTF8.GetBytes(options.Value.Key));

    /// <summary>שבוע: הקישורים נשלחים לפני האירוע, ולא צריך להיכנס מחדש ביום עצמו</summary>
    public string GuestToken(int guestId) => Create(new Claim(GuestClaim, guestId.ToString()), TimeSpan.FromDays(7));

    public string AdminToken(string? name = null) => Create(
        [new Claim(RoleClaim, AdminRole), new Claim(AdminNameClaim, CleanName(name))], TimeSpan.FromHours(12));

    /// <summary>שם המנהל מהטוקן. טוקן ישן בלי שם: "מנהל"</summary>
    public static string AdminName(ClaimsPrincipal user) =>
        user.FindFirst(AdminNameClaim)?.Value is { Length: > 0 } n ? n : DefaultAdminName;

    static string CleanName(string? name)
    {
        var n = new string((name ?? "").Where(c => !char.IsControl(c)).ToArray()).Trim();
        return n.Length == 0 ? DefaultAdminName : n.Length > 40 ? n[..40] : n;
    }

    /// <summary>טוקן מנהל תקף (חתימה ותוקף). משמש את נעילת Save the date כשהמנהל צופה באפליקציה עצמה</summary>
    public async Task<bool> IsAdminTokenAsync(string? token)
    {
        if (string.IsNullOrWhiteSpace(token)) return false;
        var res = await new JsonWebTokenHandler().ValidateTokenAsync(token, new TokenValidationParameters
        {
            IssuerSigningKey = SigningKey, ValidateIssuer = false, ValidateAudience = false, ValidateLifetime = true,
        });
        return res.IsValid && res.Claims.TryGetValue(RoleClaim, out var role) && role as string == AdminRole;
    }

    public static int GuestId(ClaimsPrincipal user) => int.Parse(user.FindFirst(GuestClaim)!.Value);

    string Create(Claim claim, TimeSpan life) => Create([claim], life);

    string Create(Claim[] claims, TimeSpan life) => new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
    {
        Subject = new ClaimsIdentity(claims),
        Expires = DateTime.UtcNow.Add(life),
        SigningCredentials = new SigningCredentials(SigningKey, SecurityAlgorithms.HmacSha256),
    });
}
