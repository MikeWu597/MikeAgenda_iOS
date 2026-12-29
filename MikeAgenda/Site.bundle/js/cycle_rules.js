// Civil dates: a missing day (e.g. February 31) is skipped, never rolled into another month.
const CycleRules = (() => {
    function config(value) {
        try {
            const obj = typeof value === 'string' ? JSON.parse(value) : value;
            return obj && typeof obj === 'object' && !Array.isArray(obj) ? obj : {};
        } catch { return {}; }
    }

    function days(type, value) {
        if (type === 'daily') return [];
        const raw = String(config(value).day ?? '').split(',').map(x => x.trim());
        if (type === 'weekly' && raw.every(x => /^[0-6]$/.test(x))) return raw.map(Number);
        if (['monthly', 'monthly_last'].includes(type) && raw.length === 1 &&
            /^(?:[1-9]|[12]\d|3[01])$/.test(raw[0])) return [Number(raw[0])];
        return null;
    }

    function localDay(value) {
        if (value instanceof Date && Number.isFinite(value.getTime())) {
            return new Date(value.getFullYear(), value.getMonth(), value.getDate());
        }
        if (typeof value !== 'string') return null;
        const m = /^([1-9]\d{3})-(\d{2})-(\d{2})(?:[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d\d:\d\d)?)?$/.exec(value);
        if (!m) return null;
        const d = new Date(+m[1], +m[2] - 1, +m[3]);
        return d.getFullYear() === +m[1] && d.getMonth() + 1 === +m[2] && d.getDate() === +m[3] ? d : null;
    }

    function matches(type, selected, date) {
        if (!selected || !date) return false;
        if (type === 'daily') return true;
        if (type === 'weekly') return selected.includes(date.getDay());
        if (type === 'monthly') return selected[0] === date.getDate();
        const last = new Date(date.getFullYear(), date.getMonth() + 1, 0);
        return selected[0] === last.getDate() - date.getDate() + 1;
    }

    function next(type, value, after = new Date()) {
        const d = localDay(after);
        const selected = days(type, value);
        if (!d || !selected) return null;
        for (let i = 0; i < 93; i++) {
            d.setDate(d.getDate() + 1);
            if (matches(type, selected, d)) return d;
        }
        return null;
    }

    function due(row, day) {
        const base = localDay(row.next);
        if (!base || !day || base > day) return false;
        // Delay and "execute today" are explicit exceptions to the normal rule.
        if (base.getTime() === day.getTime()) return true;
        const rule = config(row.cycle);
        return matches(rule.cycle, days(rule.cycle, rule.config), day);
    }

    return { config, days, localDay, next, due };
})();
if (typeof module !== 'undefined') module.exports = CycleRules;
