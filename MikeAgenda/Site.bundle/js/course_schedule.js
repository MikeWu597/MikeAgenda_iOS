// Keep civil dates as ISO strings. UTC day arithmetic avoids local DST and year boundaries.
const CourseSchedule = (() => {
    const DAY = 86400000;
    const days = [1, 2, 3, 4, 5, 6, 0];
    const dayNames = ['周日', '周一', '周二', '周三', '周四', '周五', '周六'];
    const pad = n => String(n).padStart(2, '0');
    const iso = date => `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
    const time = date => Date.parse(date + 'T00:00:00Z');
    const addDays = (date, count) => new Date(time(date) + count * DAY).toISOString().slice(0, 10);
    const monday = date => addDays(date, -(new Date(time(date)).getUTCDay() + 6) % 7);
    const shortDate = date => date.slice(5).replace('-', '/');
    const isBreak = (term, week) => term?.reading_weeks?.includes(week) ?? false;
    const dateOf = (term, week, day = 1) => addDays(term.start_date, (week - 1) * 7 + (day + 6) % 7);
    const minutes = value => {
        const [h, m] = String(value).split(':').map(Number);
        return h * 60 + m;
    };

    function localDate(value) {
        const match = /^(\d{4})-?(\d{2})-?(\d{2})$/.exec(value);
        if (!match) return null;
        const [, y, m, d] = match;
        const date = new Date(Number(y), Number(m) - 1, Number(d));
        return iso(date) === [y, m, d].join('-') ? date : null;
    }

    function semester(first, last) {
        if (!Number.isFinite(time(first)) || !Number.isFinite(time(last))) return null;
        const start = monday(first);
        const end = addDays(monday(last), 6);
        if (end < start) return null;
        return { start_date: start, end_date: end, week_count: ((time(end) - time(start)) / DAY + 1) / 7 };
    }

    // Dates, navigation and reading_weeks use calendar positions, even on a break.
    function weekOn(term, date) {
        if (!term || date < term.start_date || date > term.end_date) return null;
        return Math.floor((time(date) - time(term.start_date)) / DAY / 7) + 1;
    }

    function numberedWeekCount(term) {
        return term.week_count - (term.reading_weeks_counted === false ? (term.reading_weeks?.length ?? 0) : 0);
    }

    // Only teaching_weeks and displayed week numbers skip unnumbered breaks.
    function weekNumber(term, week) {
        if (!term || !week || week < 1 || week > term.week_count) return null;
        if (term.reading_weeks_counted !== false || !term.reading_weeks?.length) return week;
        if (isBreak(term, week)) return null;
        return week - term.reading_weeks.filter(n => n < week).length;
    }

    function isTeachingWeek(term, number) {
        return number > 0 && number <= numberedWeekCount(term) &&
            (term.reading_weeks_counted === false || !isBreak(term, number));
    }

    function inWeek(data, week) {
        const term = data.semester;
        const number = term ? weekNumber(term, week) : week;
        if (term && (number == null || isBreak(term, week))) return [];
        return (data.courses || []).filter(c => c && Number(c.is_active ?? 1) &&
            (c.semester_id == null || c.semester_id === term?.id) &&
            (c.teaching_weeks == null || c.teaching_weeks.includes(number)));
    }

    function onDate(data, date, now = new Date()) {
        const selected = iso(date);
        const today = selected === iso(now);
        return inWeek(data, weekOn(data.semester, selected))
            .filter(c => Number(c.day) === date.getDay() &&
                (!today || minutes(c.end_time) > now.getHours() * 60 + now.getMinutes()))
            .sort((a, b) => a.start_time.localeCompare(b.start_time));
    }

    function summary(weeks) {
        if (weeks == null) return '每周';
        if (!weeks.length) return '未安排周次';
        const first = weeks[0];
        const last = weeks[weeks.length - 1];
        if (weeks.length >= 3 && weeks.every((n, i) => n === first + 2 * i)) {
            return `第 ${first}–${last} 周（${first % 2 ? '单' : '双'}周）`;
        }
        const ranges = [];
        let start = first;
        for (let i = 0; i < weeks.length; i++) {
            if (weeks[i + 1] !== weeks[i] + 1) {
                ranges.push(start === weeks[i] ? start : `${start}–${weeks[i]}`);
                start = weeks[i + 1];
            }
        }
        return `第 ${ranges.join('、')} 周`;
    }

    return { days, dayNames, iso, localDate, addDays, monday, shortDate, isBreak, dateOf, minutes,
             semester, weekOn, weekNumber, numberedWeekCount, isTeachingWeek, inWeek, onDate, summary };
})();
if (typeof module !== 'undefined') module.exports = CourseSchedule;
