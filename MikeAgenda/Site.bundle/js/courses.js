const { ElMessage, ElMessageBox } = ElementPlus;

async function scheduleRequest(action, body) {
    const cookie = document.cookie.split(/;\s*/).find(c => c.startsWith('session='));
    const session = cookie && decodeURIComponent(cookie.slice('session='.length));
    if (!session) {
        window.location.href = '/login.html';
        throw new Error('请先登录');
    }
    const response = await fetch('/api/' + action, {
        method: body ? 'POST' : 'GET',
        headers: { session, 'Content-Type': 'application/json' },
        body: body && JSON.stringify({ ...body, session })
    });
    if (response.status === 401) window.location.href = '/login.html';
    const data = await response.json();
    if (!response.ok || !data.success) {
        const error = new Error(data.message || '课表操作失败');
        error.code = data.code;
        error.confirmation_id = data.confirmation_id;
        throw error;
    }
    return data;
}

// Give overlapping classes separate lanes, then use full width again after each group.
function dayBlocks(courses, start, hour) {
    const blocks = [];
    let group = [];
    let ends = [];
    function flush() {
        const width = 100 / ends.length;
        for (const { course, lane, from, to } of group) {
            blocks.push({ course, style: {
                '--course': course.course_color || '#409eff',
                top: `${(from / 60 - start) * hour + 1}px`,
                height: `${Math.max(8, (to - from) * hour / 60 - 2)}px`,
                left: `calc(${lane * width}% + 2px)`,
                width: `calc(${width}% - 4px)`
            } });
        }
        group = [];
        ends = [];
    }
    for (const course of courses) {
        const from = CourseSchedule.minutes(course.start_time);
        const to = CourseSchedule.minutes(course.end_time);
        if (group.length && ends.every(n => n <= from)) flush();
        const free = ends.findIndex(n => n <= from);
        const lane = free < 0 ? ends.length : free;
        ends[lane] = to;
        group.push({ course, lane, from, to });
    }
    if (group.length) flush();
    return blocks;
}

Vue.createApp({
    data() {
        return {
            cal: CourseSchedule, schedule: null, selectedWeek: null, view: 'week',
            today: CourseSchedule.iso(new Date()), hour: 86, touch: null, timer: null,
            dialog: false, editingTerm: false, form: {}, saving: false, loading: false, outdated: false, staleCourse: null
        };
    },
    computed: {
        loaded() { return !!this.schedule; },
        supportsSemester() { return this.loaded && 'semester' in this.schedule; },
        term() { return this.schedule?.semester; },
        currentWeek() { return this.cal.weekOn(this.term, this.today); },
        week() { return this.selectedWeek ?? this.currentWeek; },
        status() {
            if (!this.currentWeek) return this.today < this.term.start_date ? '尚未开学' : '学期已结束';
            return this.weekLabel(this.term, this.currentWeek);
        },
        weeks() {
            return Array.from({ length: this.term ? this.cal.numberedWeekCount(this.term) : 0 }, (_, i) => i + 1);
        },
        readingSummary() {
            const breaks = this.term.reading_weeks;
            return this.term.reading_weeks_counted === false
                ? breaks.map(n => this.range(n)).join('、') : this.cal.summary(breaks);
        },
        allCourses() {
            return this.schedule.courses.slice().sort((a, b) =>
                (a.day + 6) % 7 - (b.day + 6) % 7 || a.start_time.localeCompare(b.start_time));
        },
        visible() {
            return this.cal.inWeek(this.schedule, this.week).sort((a, b) => a.start_time.localeCompare(b.start_time));
        },
        start() { return Math.min(8, ...this.visible.map(c => Math.floor(this.cal.minutes(c.start_time) / 60))); },
        end() { return Math.max(18, ...this.visible.map(c => Math.ceil(this.cal.minutes(c.end_time) / 60))); },
        columns() {
            return this.cal.days.map(day => ({
                day, date: this.term && this.cal.dateOf(this.term, this.week, day),
                blocks: dayBlocks(this.visible.filter(c => Number(c.day) === day), this.start, this.hour)
            }));
        },
        title() { return this.editingTerm ? '学期设置' : this.form.id ? '编辑课程' : '添加课程'; },
        preview() {
            const dates = this.cal.semester(this.form.first, this.form.last);
            if (!dates) return null;
            return { ...dates, reading_weeks: this.form.reading_weeks.filter(n => n <= dates.week_count),
                reading_weeks_counted: this.form.reading_weeks_counted };
        },
        reading() { return this.preview.reading_weeks; },
        weekCells() {
            const term = this.editingTerm ? this.preview : this.term;
            if (!term) return [];
            return Array.from({ length: term.week_count }, (_, i) => {
                const position = i + 1;
                const number = this.cal.weekNumber(term, position);
                const date = this.cal.shortDate(this.cal.dateOf(term, position, this.editingTerm ? 1 : this.form.day));
                return { position, number, date, paused: this.cal.isBreak(term, position),
                    label: `${this.weekLabel(term, position)}，${date}` };
            });
        },
        effective() { return (this.form.teaching_weeks ?? this.weeks).filter(n => this.cal.isTeachingWeek(this.term, n)); },
        invalidTime() { return this.form.start_time >= this.form.end_time; },
        missingWeeks() {
            if (!this.form.is_active || this.editingTerm || !this.term) return false;
            if (this.form.teaching_weeks?.length === 0) return true;
            const original = this.schedule.courses.find(c => c.id === this.form.id);
            if (Number(original?.is_active) &&
                JSON.stringify(original.teaching_weeks) === JSON.stringify(this.form.teaching_weeks)) return false;
            return this.effective.length === 0;
        },
        canSave() {
            if (this.outdated || this.staleCourse) return false;
            if (this.editingTerm) return Boolean(this.preview && this.form.name.trim());
            return Boolean(this.form.course_code?.trim() && this.form.course_name?.trim() &&
                this.form.start_time && this.form.end_time && !this.invalidTime && !this.missingWeeks);
        }
    },
    methods: {
        goBack() { window.location.href = '/dash.html'; },
        editError(error) {
            if (error?.code === 'SEMESTER_CHANGED') {
                this.outdated = true;
                return;
            }
            if (error?.code === 'COURSE_CHANGED') this.staleCourse = error;
            if (error instanceof Error) ElMessage.error(error.message);
        },
        editorClosed() {
            if (this.outdated || this.staleCourse) {
                this.outdated = false;
                this.staleCourse = null;
                this.reload();
            }
        },
        range(n) {
            const { dateOf, shortDate } = this.cal;
            return `${shortDate(dateOf(this.term, n))}–${shortDate(dateOf(this.term, n, 0))}`;
        },
        weekLabel(term, position, compact = false) {
            const number = this.cal.weekNumber(term, position);
            if (number == null) return 'Reading Week';
            const suffix = compact ? ' 停课' : '（Reading Week）';
            return `第 ${number} 周` + (this.cal.isBreak(term, position) ? suffix : '');
        },
        weekTotal(term) {
            const count = this.cal.numberedWeekCount(term);
            return `共 ${term.week_count} 周` + (count === term.week_count ? '' : `，${count} 周计入周号`);
        },
        courseTitle(c) { return `${c.course_code} ${c.course_name}\n${c.start_time}–${c.end_time} ${c.venue || ''}`; },
        neighbor(delta) {
            return (this.week ?? (this.today < this.term.start_date ? 0 : this.term.week_count + 1)) + delta;
        },
        canMove(delta) {
            return this.term && this.neighbor(delta) > 0 && this.neighbor(delta) <= this.term.week_count;
        },
        move(delta) {
            if (!this.canMove(delta)) return;
            const next = this.neighbor(delta);
            this.selectedWeek = next === this.currentWeek ? null : next;
        },
        startSwipe(event) { this.touch = event.touches[0]; },
        endSwipe(event) {
            if (!this.touch || !event.changedTouches.length) return;
            const dx = event.changedTouches[0].clientX - this.touch.clientX;
            const dy = event.changedTouches[0].clientY - this.touch.clientY;
            if (Math.abs(dx) > Math.max(55, 1.6 * Math.abs(dy))) this.move(dx < 0 ? 1 : -1);
            this.touch = null;
        },
        openTerm() {
            this.editingTerm = true;
            const first = this.term?.start_date || this.cal.monday(this.today);
            this.form = {
                name: this.term?.name || '', first,
                last: this.term?.end_date || this.cal.addDays(first, 18 * 7 - 1),
                reading_weeks: [...(this.term?.reading_weeks || [])],
                reading_weeks_counted: this.term?.reading_weeks_counted ?? true
            };
            this.dialog = true;
        },
        openCourse(course) {
            this.editingTerm = false;
            this.form = {
                id: course?.id, course_revision: course?.course_revision, course_code: course?.course_code || '', course_name: course?.course_name || '',
                course_color: course?.course_color || '#409eff', venue: course?.venue || '',
                instructor_name: course?.instructor_name || '', day: Number(course?.day ?? 1),
                start_time: course?.start_time || '09:00', end_time: course?.end_time || '10:00',
                is_active: course ? Boolean(Number(course.is_active)) : true,
                teaching_weeks: course?.teaching_weeks?.slice() ?? null
            };
            this.dialog = true;
        },
        toggleWeek(n) {
            const key = this.editingTerm ? 'reading_weeks' : 'teaching_weeks';
            const selected = new Set(this.form[key] ?? this.weeks);
            if (selected.has(n)) selected.delete(n);
            else selected.add(n);
            this.form[key] = [...selected].sort((a, b) => a - b);
        },
        apply(data) {
            if (data.semester?.start_date !== this.term?.start_date || this.selectedWeek > data.semester?.week_count) {
                this.selectedWeek = null;
            }
            this.schedule = data;
            this.today = this.cal.iso(new Date());
        },
        async reload() {
            if (this.loading || this.saving || this.dialog) return;
            this.loading = true;
            try {
                this.apply(await scheduleRequest('getCourses'));
            } catch (error) {
                ElMessage.error(error.message);
            } finally {
                this.loading = false;
            }
        },
        async persist(action, body) {
            let result;
            try {
                result = await scheduleRequest(action, body);
            } catch (error) {
                const trim = error.code === 'TRIM_WEEKS';
                if (!trim && error.code !== 'COURSE_CONFLICT') throw error;
                await ElMessageBox.confirm(error.message, trim ? '确认调整周次' : '上课时间冲突', {
                    type: 'warning', confirmButtonText: trim ? '移除并保存' : '仍然保存', cancelButtonText: '取消'
                });
                const permission = trim ? 'confirm_trim' : 'allow_conflict';
                result = await scheduleRequest(action, { ...body, [permission]: true, confirmation_id: error.confirmation_id });
            }
            this.dialog = false;
            this.apply(result.courses ? result : await scheduleRequest('getCourses'));
            ElMessage.success(result.message || '已保存');
        },
        async submit() {
            if (this.saving || !this.canSave) return;
            this.saving = true;
            try {
                const semester_revision = this.term?.revision ?? 0;
                if (this.editingTerm) {
                    const { start_date, end_date } = this.preview;
                    await this.persist('setSemester', {
                        name: this.form.name, start_date, end_date, reading_weeks: this.reading,
                        reading_weeks_counted: this.form.reading_weeks_counted, semester_revision
                    });
                } else {
                    await this.persist('addOrUpdateCourse', {
                        ...this.form, semester_id: this.term?.id, semester_revision
                    });
                }
            } catch (error) {
                this.editError(error);
            } finally {
                this.saving = false;
            }
        },
        async remove() {
            if (this.saving || !this.form.id) return;
            if (this.staleCourse) return this.editError(this.staleCourse);
            this.saving = true;
            try {
                await ElMessageBox.confirm(`将删除“${this.form.course_name}”的所有授课周次。`, '删除课程？', {
                    type: 'warning', confirmButtonText: '删除', cancelButtonText: '取消'
                });
                await this.persist('deleteCourse', {
                    id: this.form.id, course_revision: this.form.course_revision, semester_revision: this.term?.revision ?? 0
                });
            } catch (error) {
                this.editError(error);
            } finally {
                this.saving = false;
            }
        }
    },
    mounted() {
        this.reload();
        this.timer = setInterval(() => { this.today = this.cal.iso(new Date()); }, 60000);
        window.addEventListener('focus', this.reload);
    },
    beforeUnmount() {
        clearInterval(this.timer);
        window.removeEventListener('focus', this.reload);
    }
}).use(ElementPlus).mount('#app');
