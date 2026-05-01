import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.ActivityMonitor;
import Toybox.Position;
import Toybox.Weather;

class LiamWearsWatchFaceView extends WatchUi.WatchFace {
    const ACCENT      = 0x68D36F;  // oklch(0.78 0.17 145) → sRGB, the design's mint green
    const FOREGROUND  = 0xEDEDED;

    const ICON_SIZE = 40;

    var _timeFont     as Graphics.FontReference?;
    var _heartIcon    as WatchUi.BitmapResource?;
    var _stepsIcon    as WatchUi.BitmapResource?;
    var _sunriseIcon  as WatchUi.BitmapResource?;
    var _sunsetIcon   as WatchUi.BitmapResource?;

    function initialize() {
        WatchFace.initialize();
    }

    function onLayout(dc as Graphics.Dc) as Void {
        _timeFont    = WatchUi.loadResource(Rez.Fonts.TimeFont)        as Graphics.FontReference;
        _heartIcon   = WatchUi.loadResource(Rez.Drawables.HeartIcon)   as WatchUi.BitmapResource;
        _stepsIcon   = WatchUi.loadResource(Rez.Drawables.StepsIcon)   as WatchUi.BitmapResource;
        _sunriseIcon = WatchUi.loadResource(Rez.Drawables.SunriseIcon) as WatchUi.BitmapResource;
        _sunsetIcon  = WatchUi.loadResource(Rez.Drawables.SunsetIcon)  as WatchUi.BitmapResource;
    }

    function onShow() as Void {}
    function onHide() as Void {}

    function onUpdate(dc as Graphics.Dc) as Void {
        var w  = dc.getWidth();
        var h  = dc.getHeight();
        var cx = w / 2;
        var cy = h / 2;

        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        var clockTime = System.getClockTime();
        var now       = Time.now();
        var date      = Gregorian.info(now, Time.FORMAT_MEDIUM);
        var settings  = System.getDeviceSettings();

        drawDate(dc, cx, h, date);
        drawTime(dc, cx, cy, clockTime, settings.is24Hour);
        drawHealth(dc, w, h);
        drawSunRow(dc, cx, h, now, settings.is24Hour);
    }

    // ── Date — top center, uppercase month (e.g. "17 APR") ──────────────
    function drawDate(dc as Graphics.Dc, cx as Number, h as Number, date as Gregorian.Info) as Void {
        var dateStr = date.day.format("%d") + " " + date.month.toUpper();
        var y = (h * 19) / 100;
        dc.setColor(FOREGROUND, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y, Graphics.FONT_SMALL, dateStr,
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // ── Time — baseline-aligned hours + minutes, no colon ───────────────
    function drawTime(dc as Graphics.Dc, cx as Number, cy as Number,
                      clockTime as System.ClockTime, is24Hour as Boolean) as Void {
        var hour = clockTime.hour;
        var hourStr;
        if (is24Hour) {
            hourStr = hour.format("%02d");
        } else {
            if (hour == 0)      { hour = 12; }
            else if (hour > 12) { hour -= 12; }
            hourStr = hour.format("%d");
        }
        var minStr = clockTime.min.format("%02d");

        var hourDim = dc.getTextDimensions(hourStr, _timeFont);
        var minDim  = dc.getTextDimensions(minStr,  _timeFont);

        var gap    = 4;
        var totalW = hourDim[0] + gap + minDim[0];
        var y      = cy - 10;  // small lift to balance the bottom complications
        var hX     = cx - totalW / 2;
        var mX     = hX + hourDim[0] + gap;

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(hX, y, _timeFont, hourStr,
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        dc.setColor(ACCENT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(mX, y, _timeFont, minStr,
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // ── Health complications — HR bottom-left, steps bottom-right ───────
    function drawHealth(dc as Graphics.Dc, w as Number, h as Number) as Void {
        var y      = (h * 70) / 100;
        var leftX  = (w * 12) / 100;
        var rightX = w - (w * 12) / 100;
        var gap    = 4;
        var halfIcon = ICON_SIZE / 2;

        var hr    = readHeartRate();
        var steps = readSteps();

        // Left: heart icon + bpm. Icon centered at (leftX + halfIcon, y).
        var hrStr = (hr > 0) ? hr.format("%d") : "--";
        if (_heartIcon != null) {
            dc.drawBitmap(leftX, y - halfIcon, _heartIcon);
        }
        dc.setColor(FOREGROUND, Graphics.COLOR_TRANSPARENT);
        dc.drawText(leftX + ICON_SIZE + gap, y, Graphics.FONT_SMALL, hrStr,
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        // Right: steps text right-anchored to rightX, footprint icon to its left.
        var stepsStr = formatSteps(steps);
        var stepsDim = dc.getTextDimensions(stepsStr, Graphics.FONT_SMALL);
        var textX    = rightX - stepsDim[0];
        if (_stepsIcon != null) {
            dc.drawBitmap(textX - gap - ICON_SIZE, y - halfIcon, _stepsIcon);
        }
        dc.drawText(textX, y, Graphics.FONT_SMALL, stepsStr,
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // ── Sun row — bottom center, next solar event (sunrise or sunset) ──
    function drawSunRow(dc as Graphics.Dc, cx as Number, h as Number,
                        now as Time.Moment, is24Hour as Boolean) as Void {
        var y = h - (h * 12) / 100;
        var event = computeSunEvent(now);

        var gap = 4;
        var sunStr;
        var isRise;
        if (event == null) {
            sunStr = "--:--";
            isRise = true;
        } else {
            isRise = event[0];
            var eh = event[1];
            var em = event[2];
            if (is24Hour) {
                sunStr = eh.format("%d") + ":" + em.format("%02d");
            } else {
                var ampm = (eh >= 12) ? "p" : "a";
                if (eh == 0) { eh = 12; } else if (eh > 12) { eh -= 12; }
                sunStr = eh.format("%d") + ":" + em.format("%02d") + ampm;
            }
        }
        var dim   = dc.getTextDimensions(sunStr, Graphics.FONT_SMALL);
        var grpW  = ICON_SIZE + gap + dim[0];
        var iconX = cx - grpW / 2;
        var textX = iconX + ICON_SIZE + gap;

        var icon = isRise ? _sunriseIcon : _sunsetIcon;
        if (icon != null) {
            dc.drawBitmap(iconX, y - ICON_SIZE / 2, icon);
        }
        dc.setColor(FOREGROUND, Graphics.COLOR_TRANSPARENT);
        dc.drawText(textX, y, Graphics.FONT_SMALL, sunStr,
                    Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // ── Data helpers ─────────────────────────────────────────────────────
    function readHeartRate() as Number {
        var iter = ActivityMonitor.getHeartRateHistory(1, true);
        if (iter != null) {
            var s = iter.next();
            if (s != null && s.heartRate != null
                && s.heartRate != ActivityMonitor.INVALID_HR_SAMPLE) {
                return s.heartRate;
            }
        }
        return 0;
    }

    function readSteps() as Number {
        var info = ActivityMonitor.getInfo();
        if (info != null && info.steps != null) { return info.steps; }
        return 0;
    }

    function formatSteps(n as Number) as String {
        if (n < 1000) { return n.format("%d"); }
        var thou = n / 1000;
        var rem  = n % 1000;
        return thou.format("%d") + "," + rem.format("%03d");
    }

    // Returns [isRise, hour, min] for the next solar event, or null if unknown.
    // Picks today's sunrise → today's sunset → tomorrow's sunrise depending on `now`.
    function computeSunEvent(now as Time.Moment) as Array? {
        var posInfo = Position.getInfo();
        if (posInfo == null || posInfo.position == null) { return null; }
        var loc = posInfo.position;

        var sunrise = Weather.getSunrise(loc, now);
        var sunset  = Weather.getSunset(loc, now);
        if (sunrise == null || sunset == null) { return null; }

        var event;
        var isRise;
        if (now.value() < sunrise.value()) {
            event = sunrise;
            isRise = true;
        } else if (now.value() < sunset.value()) {
            event = sunset;
            isRise = false;
        } else {
            var tomorrow = now.add(new Time.Duration(86400));
            event = Weather.getSunrise(loc, tomorrow);
            if (event == null) { return null; }
            isRise = true;
        }

        var info = Gregorian.info(event, Time.FORMAT_SHORT);
        return [isRise, info.hour, info.min];
    }

}
