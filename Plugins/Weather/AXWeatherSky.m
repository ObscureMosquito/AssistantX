#import "AXWeatherSky.h"
#include <math.h>

#define AX_RAD (M_PI / 180.0)

static double AXJulianDay(NSInteger year, NSInteger month, NSInteger day)
{
    if (month <= 2) {
        year -= 1;
        month += 12;
    }

    double a = floor(year / 100.0), b = 2 - a + floor(a / 4.0);
    return floor(365.25 * (year + 4716)) + floor(30.6001 * (month + 1)) + day + b - 1524.5;
}

static void AXSunPosition(double t, double* declination, double* equationOfTime)
{
    double l0 = fmod(280.46646 + t * (36000.76983 + t * 0.0003032), 360.0);
    double m = 357.52911 + t * (35999.05029 - 0.0001537 * t);
    double e = 0.016708634 - t * (0.000042037 + 0.0000001267 * t);
    double c = sin(m * AX_RAD) * (1.914602 - t * (0.004817 + 0.000014 * t)) +
               sin(2 * m * AX_RAD) * (0.019993 - 0.000101 * t) + sin(3 * m * AX_RAD) * 0.000289;
    double trueLong = l0 + c;
    double omega = 125.04 - 1934.136 * t;
    double lambda = trueLong - 0.00569 - 0.00478 * sin(omega * AX_RAD);
    double eps0 = 23.0 + (26.0 + (21.448 - t * (46.815 + t * (0.00059 - t * 0.001813))) / 60.0) / 60.0;
    double eps = eps0 + 0.00256 * cos(omega * AX_RAD);
    *declination = asin(sin(eps * AX_RAD) * sin(lambda * AX_RAD)) / AX_RAD;
    double y = tan(eps * AX_RAD / 2) * tan(eps * AX_RAD / 2);
    *equationOfTime =
        4 / AX_RAD *
        (y * sin(2 * l0 * AX_RAD) - 2 * e * sin(m * AX_RAD) + 4 * e * y * sin(m * AX_RAD) * cos(2 * l0 * AX_RAD) -
         0.5 * y * y * sin(4 * l0 * AX_RAD) - 1.25 * e * e * sin(2 * m * AX_RAD));
}

static double AXSunEvent(double jd, double latitude, double longitude, BOOL rising, AXSunDay* always)
{
    double minutes = 720;
    for (int pass = 0; pass < 2; pass++) {
        double t = (jd + minutes / 1440.0 - 2451545.0) / 36525.0;
        double declination, eqTime;
        AXSunPosition(t, &declination, &eqTime);
        double cosH = (cos(90.833 * AX_RAD) - sin(latitude * AX_RAD) * sin(declination * AX_RAD)) /
                      (cos(latitude * AX_RAD) * cos(declination * AX_RAD));
        if (cosH < -1 || cosH > 1) {
            *always = cosH < -1 ? AXSunAlwaysUp : AXSunAlwaysDown;
            return NAN;
        }

        double hourAngle = acos(cosH) / AX_RAD * (rising ? 1 : -1);
        minutes = 720 - 4 * (longitude + hourAngle) - eqTime;
    }
    return minutes;
}

AXSunDay AXSunTimesUTC(NSInteger year, NSInteger month, NSInteger day, double latitude, double longitude,
                       double* outRise, double* outSet)
{
    double jd = AXJulianDay(year, month, day);
    AXSunDay always = AXSunRisesAndSets;
    double rise = AXSunEvent(jd, latitude, longitude, YES, &always);
    double set = AXSunEvent(jd, latitude, longitude, NO, &always);
    if (isnan(rise) || isnan(set)) {
        return always;
    }

    *outRise = rise;
    *outSet = set;
    return AXSunRisesAndSets;
}

#define AX_SYNODIC 29.530588861

static double AXMoonPhaseJDE(double k)
{
    double t = k / 1236.85;
    double jde =
        2451550.09766 + AX_SYNODIC * k + 0.00015437 * t * t - 0.000000150 * t * t * t + 0.00000000073 * t * t * t * t;
    double e = 1 - 0.002516 * t - 0.0000074 * t * t;
    double m = (2.5534 + 29.10535670 * k - 0.0000014 * t * t) * AX_RAD;
    double mp = (201.5643 + 385.81693528 * k + 0.0107582 * t * t + 0.00001238 * t * t * t) * AX_RAD;
    double f = (160.7108 + 390.67050284 * k - 0.0016118 * t * t - 0.00000227 * t * t * t) * AX_RAD;
    double om = (124.7746 - 1.56375588 * k + 0.0020672 * t * t) * AX_RAD;
    double phase = k - floor(k);
    if ((phase > 0.1 && phase < 0.4) || phase > 0.6) {
        double w = 0.00306 - 0.00038 * e * cos(m) + 0.00026 * cos(mp) - 0.00002 * cos(mp - m) + 0.00002 * cos(mp + m) +
                   0.00002 * cos(2 * f);
        double q = -0.62801 * sin(mp) + 0.17172 * e * sin(m) - 0.01183 * e * sin(mp + m) + 0.00862 * sin(2 * mp) +
                   0.00804 * sin(2 * f) + 0.00454 * e * sin(mp - m) + 0.00204 * e * e * sin(2 * m) -
                   0.00180 * sin(mp - 2 * f) - 0.00070 * sin(mp + 2 * f) - 0.00040 * sin(3 * mp) -
                   0.00034 * e * sin(2 * mp - m) + 0.00032 * e * sin(m + 2 * f) + 0.00032 * e * sin(m - 2 * f) -
                   0.00028 * e * e * sin(mp + 2 * m) + 0.00027 * e * sin(2 * mp + m) - 0.00017 * sin(om) -
                   0.00005 * sin(mp - m - 2 * f) + 0.00004 * sin(2 * mp + 2 * f) - 0.00004 * sin(mp + m + 2 * f) +
                   0.00004 * sin(mp - 2 * m) + 0.00003 * sin(mp + m - 2 * f) + 0.00003 * sin(3 * m) +
                   0.00002 * sin(2 * mp - 2 * f) + 0.00002 * sin(mp - m + 2 * f) - 0.00002 * sin(3 * mp + m);
        return jde + q + (phase < 0.5 ? w : -w);
    }

    BOOL full = phase > 0.25;
    double c = full
                   ? -0.40614 * sin(mp) + 0.17302 * e * sin(m) + 0.01614 * sin(2 * mp) + 0.01043 * sin(2 * f) +
                         0.00734 * e * sin(mp - m) - 0.00515 * e * sin(mp + m) + 0.00209 * e * e * sin(2 * m) -
                         0.00111 * sin(mp - 2 * f) - 0.00057 * sin(mp + 2 * f) + 0.00056 * e * sin(2 * mp + m) -
                         0.00042 * sin(3 * mp) + 0.00042 * e * sin(m + 2 * f) + 0.00038 * e * sin(m - 2 * f) -
                         0.00024 * e * sin(2 * mp - m) - 0.00017 * sin(om) - 0.00007 * sin(mp + 2 * m) +
                         0.00004 * sin(2 * mp - 2 * f) + 0.00004 * sin(3 * m) + 0.00003 * sin(mp + m - 2 * f) +
                         0.00003 * sin(2 * mp + 2 * f) - 0.00003 * sin(mp + m + 2 * f) + 0.00003 * sin(mp - m + 2 * f) -
                         0.00002 * sin(mp - m - 2 * f) - 0.00002 * sin(3 * mp + m) + 0.00002 * sin(4 * mp)
                   : -0.40720 * sin(mp) + 0.17241 * e * sin(m) + 0.01608 * sin(2 * mp) + 0.01039 * sin(2 * f) +
                         0.00739 * e * sin(mp - m) - 0.00514 * e * sin(mp + m) + 0.00208 * e * e * sin(2 * m) -
                         0.00111 * sin(mp - 2 * f) - 0.00057 * sin(mp + 2 * f) + 0.00056 * e * sin(2 * mp + m) -
                         0.00042 * sin(3 * mp) + 0.00042 * e * sin(m + 2 * f) + 0.00038 * e * sin(m - 2 * f) -
                         0.00024 * e * sin(2 * mp - m) - 0.00017 * sin(om) - 0.00007 * sin(mp + 2 * m) +
                         0.00004 * sin(2 * mp - 2 * f) + 0.00004 * sin(3 * m) + 0.00003 * sin(mp + m - 2 * f) +
                         0.00003 * sin(2 * mp + 2 * f) - 0.00003 * sin(mp + m + 2 * f) + 0.00003 * sin(mp - m + 2 * f) -
                         0.00002 * sin(mp - m - 2 * f) - 0.00002 * sin(3 * mp + m) + 0.00002 * sin(4 * mp);
    return jde + c;
}

static double AXJulianFromDate(NSDate* date)
{
    return date.timeIntervalSince1970 / 86400.0 + 2440587.5;
}

static NSDate* AXDateFromJulian(double jd)
{
    return [NSDate dateWithTimeIntervalSince1970:(jd - 2440587.5) * 86400.0];
}

NSDate* AXMoonNext(NSDate* date, BOOL full)
{
    double jd = AXJulianFromDate(date);
    double k = floor((jd - 2451550.09766) / AX_SYNODIC) - 1 + (full ? 0.5 : 0);
    for (int i = 0; i < 4; i++, k += 1) {
        double when = AXMoonPhaseJDE(k);
        if (when >= jd) {
            return AXDateFromJulian(when);
        }
    }
    return AXDateFromJulian(AXMoonPhaseJDE(k));
}

AXMoonPhase AXMoonPhaseAt(NSDate* date)
{
    double jd = AXJulianFromDate(date);
    double k = floor((jd - 2451550.09766) / AX_SYNODIC) - 1;
    double lastNew = AXMoonPhaseJDE(k);
    while (AXMoonPhaseJDE(k + 1) <= jd) {
        lastNew = AXMoonPhaseJDE(++k);
    }
    double nextNew = AXMoonPhaseJDE(k + 1), full = AXMoonPhaseJDE(k + 0.5);
    if (jd - lastNew < 0.5 || nextNew - jd < 0.5) {
        return AXMoonNew;
    }

    if (fabs(jd - full) < 0.5) {
        return AXMoonFull;
    }

    double firstQuarter = AXMoonPhaseJDE(k + 0.25), lastQuarter = AXMoonPhaseJDE(k + 0.75);
    if (fabs(jd - firstQuarter) < 0.5) {
        return AXMoonFirstQuarter;
    }

    if (fabs(jd - lastQuarter) < 0.5) {
        return AXMoonLastQuarter;
    }

    if (jd < firstQuarter) {
        return AXMoonWaxingCrescent;
    }

    if (jd < full) {
        return AXMoonWaxingGibbous;
    }

    if (jd < lastQuarter) {
        return AXMoonWaningGibbous;
    }

    return AXMoonWaningCrescent;
}
