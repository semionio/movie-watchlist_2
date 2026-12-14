let authToken = null;
let currentUser = null;
let lastGenreReport = [];

const statusLabels = {
  planned: 'Запланировано',
  watching: 'Смотрю',
  watched: 'Просмотрено',
  dropped: 'Отложено'
};

function fillLogin(u, p) {
  document.getElementById('login-username').value = u;
  document.getElementById('login-password').value = p;
}

function showAlert(msg, type = 'success') {
  const box = document.getElementById('global-alert');
  box.textContent = msg;
  box.className = `alert alert-${type} no-print`;
}

function clearAlert() {
  document.getElementById('global-alert').className = 'alert hidden no-print';
}

async function apiFetch(url, options = {}) {
  const headers = { 'Content-Type': 'application/json', ...(options.headers || {}) };
  if (authToken) headers['Authorization'] = `Bearer ${authToken}`;
  const res = await fetch(url, { ...options, headers });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const detail = data.sqlState ? `[PostgreSQL ${data.sqlState}] ${data.error}: ${data.detail}` : (data.error || `Ошибка HTTP ${res.status}`);
    throw new Error(detail);
  }
  return data;
}

document.getElementById('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const errBox = document.getElementById('login-error');
  errBox.classList.add('hidden');
  try {
    const username = document.getElementById('login-username').value;
    const password = document.getElementById('login-password').value;
    const res = await apiFetch('/api/auth/login', {
      method: 'POST',
      body: JSON.stringify({ username, password })
    });
    authToken = res.token;
    currentUser = res.user;
    document.getElementById('login-screen').classList.add('hidden');
    document.getElementById('app-screen').classList.remove('hidden');
    document.getElementById('current-user-badge').textContent = `${currentUser.username} (${currentUser.role})`;
    await initAppData();
  } catch (err) {
    errBox.textContent = 'Неверный логин или пароль. Попробуйте тестовые учётные записи ниже.';
    errBox.classList.remove('hidden');
  }
});

function logout() {
  authToken = null;
  currentUser = null;
  clearAlert();
  document.getElementById('app-screen').classList.add('hidden');
  document.getElementById('login-screen').classList.remove('hidden');
}

document.querySelectorAll('.nav-btn').forEach(btn => {
  btn.addEventListener('click', async () => {
    clearAlert();
    document.querySelectorAll('.nav-btn').forEach(b => b.classList.remove('active'));
    btn.classList.add('active');
    const tab = btn.dataset.tab;
    document.querySelectorAll('.tab-panel').forEach(p => p.classList.add('hidden'));
    document.getElementById(`tab-${tab}`).classList.remove('hidden');
    if (tab === 'catalog') await loadMovies();
    if (tab === 'watchlist') await loadWatchlist();
    if (tab === 'reviews') await loadReviews();
    if (tab === 'reports') await loadReports();
    if (tab === 'audit') await loadAudit();
  });
});

async function initAppData() {
  const [directors, genres] = await Promise.all([apiFetch('/api/directors'), apiFetch('/api/genres')]);
  const dirSel = document.getElementById('m-director');
  dirSel.innerHTML = directors.map(d => `<option value="${d.id}">${d.fullName} (${d.country})</option>`).join('');
  const gSel = document.getElementById('m-genre');
  const gFilter = document.getElementById('filter-genre');
  gSel.innerHTML = genres.map(g => `<option value="${g.id}">${g.name}</option>`).join('');
  gFilter.innerHTML = '<option value="">Все жанры</option>' + genres.map(g => `<option value="${g.name}">${g.name}</option>`).join('');
  await loadMovies();
}

async function loadMovies() {
  try {
    const search = document.getElementById('filter-search').value;
    const genre = document.getElementById('filter-genre').value;
    const params = new URLSearchParams();
    if (search) params.set('search', search);
    if (genre) params.set('genre', genre);
    const movies = await apiFetch('/api/movies?' + params.toString());
    const tbody = document.querySelector('#movies-table tbody');
    tbody.innerHTML = movies.map(m => `
      <tr>
        <td><strong>${m.title}</strong></td>
        <td>${m.releaseYear}</td>
        <td>${m.durationMin}</td>
        <td>${m.directorName}</td>
        <td>${m.genresList}</td>
        <td><strong>${Number(m.avgRating).toFixed(2)}</strong></td>
        <td>${m.reviewsCount}</td>
        <td class="no-print">
          <button class="btn btn-small btn-outline" onclick="addToWatchlist(${m.id})">+ В список</button>
          <button class="btn btn-small btn-danger" onclick="deleteMovie(${m.id})">Удалить</button>
        </td>
      </tr>
    `).join('');
  } catch (err) {
    showAlert(err.message, 'danger');
  }
}

async function addToWatchlist(movieId) {
  try {
    const res = await apiFetch('/api/watchlist/upsert', {
      method: 'POST',
      body: JSON.stringify({ movieId, status: 'planned', priority: 4 })
    });
    showAlert(res.message, 'success');
  } catch (err) {
    showAlert(err.message, 'danger');
  }
}

async function deleteMovie(id) {
  try {
    await apiFetch(`/api/movies/${id}`, { method: 'DELETE' });
    showAlert(`Фильм ID ${id} удалён. Запись добавлена триггером в audit_log.`, 'success');
    await loadMovies();
  } catch (err) {
    showAlert(err.message, 'danger');
  }
}

function openMovieModal() { document.getElementById('movie-modal').classList.remove('hidden'); }
function closeModal(id) { document.getElementById(id).classList.add('hidden'); }

document.getElementById('movie-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    await apiFetch('/api/movies', {
      method: 'POST',
      body: JSON.stringify({
        title: document.getElementById('m-title').value,
        originalTitle: document.getElementById('m-orig').value || null,
        releaseYear: Number(document.getElementById('m-year').value),
        durationMin: Number(document.getElementById('m-dur').value),
        directorId: Number(document.getElementById('m-director').value),
        genreIds: [Number(document.getElementById('m-genre').value)],
        description: document.getElementById('m-desc').value || null
      })
    });
    closeModal('movie-modal');
    showAlert('Фильм успешно добавлен в каталог (аудит зафиксирован триггером).', 'success');
    await loadMovies();
  } catch (err) {
    closeModal('movie-modal');
    showAlert(err.message, 'danger');
  }
});

async function loadWatchlist() {
  const tbody = document.querySelector('#watchlist-table tbody');
  try {
    const status = document.getElementById('watchlist-status-filter').value;
    const url = status ? `/api/watchlist?status=${status}` : '/api/watchlist';
    const items = await apiFetch(url);
    tbody.innerHTML = items.map(i => `
      <tr>
        <td><strong>${i.movieTitle}</strong></td>
        <td>${i.releaseYear}</td>
        <td>${i.durationMin}</td>
        <td><span class="badge badge-${i.status}">${statusLabels[i.status] || i.status}</span></td>
        <td>${i.priority} / 5</td>
        <td>${Number(i.avgRating).toFixed(2)}</td>
        <td class="no-print">
          <button class="btn btn-small btn-primary" onclick="openRateModal(${i.movieId}, '${i.movieTitle.replace(/'/g, '')}')">Оценить и завершить</button>
        </td>
      </tr>
    `).join('');
  } catch (err) {
    tbody.innerHTML = `<tr><td colspan="7">${err.message}</td></tr>`;
    showAlert(err.message, 'danger');
  }
}

function openRateModal(movieId, title) {
  document.getElementById('rate-movie-id').value = movieId;
  document.getElementById('rate-movie-title').textContent = `Фильм: ${title}`;
  document.getElementById('rate-modal').classList.remove('hidden');
}

document.getElementById('rate-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  try {
    const res = await apiFetch('/api/watchlist/complete-and-rate', {
      method: 'POST',
      body: JSON.stringify({
        movieId: Number(document.getElementById('rate-movie-id').value),
        rating: Number(document.getElementById('rate-value').value),
        comment: document.getElementById('rate-comment').value || null
      })
    });
    closeModal('rate-modal');
    showAlert(res.message, 'success');
    await loadWatchlist();
  } catch (err) {
    closeModal('rate-modal');
    showAlert(err.message, 'danger');
  }
});

async function loadReviews() {
  try {
    const reviews = await apiFetch('/api/reviews');
    document.querySelector('#reviews-table tbody').innerHTML = reviews.map(r => `
      <tr>
        <td><strong>${r.movieTitle}</strong></td>
        <td>${r.username}</td>
        <td><strong>${r.rating} / 10</strong></td>
        <td>${r.comment || '—'}</td>
        <td>${new Date(r.updatedAt).toLocaleString('ru-RU')}</td>
      </tr>
    `).join('');
  } catch (err) {
    showAlert(err.message, 'danger');
  }
}

async function loadReports() {
  try {
    const genres = await apiFetch('/api/reports/genres');
    lastGenreReport = genres;
    document.querySelector('#report-genres-table tbody').innerHTML = genres.map(g => `
      <tr>
        <td>${g.popularityRank}</td>
        <td><strong>${g.genreName}</strong></td>
        <td>${g.moviesCount}</td>
        <td>${Number(g.avgDurationMin).toFixed(1)}</td>
        <td>${Number(g.avgGenreRating).toFixed(2)}</td>
      </tr>
    `).join('');
  } catch (err) {
    showAlert(err.message, 'danger');
  }

  const wBody = document.querySelector('#report-watchlist-table tbody');
  try {
    const stats = await apiFetch('/api/reports/my-watchlist');
    wBody.innerHTML = stats.map(s => `
      <tr>
        <td>${statusLabels[s.status] || s.status}</td>
        <td>${s.moviesCount}</td>
        <td>${s.totalMinutes}</td>
        <td>${(s.totalMinutes / 60).toFixed(1)}</td>
        <td>${Number(s.avgUserRating).toFixed(2)}</td>
      </tr>
    `).join('');
  } catch (err) {
    wBody.innerHTML = `<tr><td colspan="5">${err.message}</td></tr>`;
  }
}

async function loadAudit() {
  const tbody = document.querySelector('#audit-table tbody');
  try {
    const rows = await apiFetch('/api/reports/audit');
    tbody.innerHTML = rows.map(a => `
      <tr>
        <td>${a.id}</td>
        <td>${a.tableName}</td>
        <td><strong>${a.operation}</strong></td>
        <td>${a.recordId}</td>
        <td>${a.changedBy}</td>
        <td>${new Date(a.changedAt).toLocaleString('ru-RU')}</td>
      </tr>
    `).join('');
  } catch (err) {
    tbody.innerHTML = `<tr><td colspan="6">${err.message}</td></tr>`;
    showAlert(err.message, 'danger');
  }
}

function exportReportCsv() {
  if (!lastGenreReport.length) return;
  const header = 'Ранг;Жанр;Количество фильмов;Средняя длительность (мин);Средний рейтинг\n';
  const rows = lastGenreReport.map(g => `${g.popularityRank};${g.genreName};${g.moviesCount};${g.avgDurationMin};${g.avgGenreRating}`).join('\n');
  const blob = new Blob(['\uFEFF' + header + rows], { type: 'text/csv;charset=utf-8;' });
  const link = document.createElement('a');
  link.href = URL.createObjectURL(blob);
  link.download = 'movie_watchlist_genre_report.csv';
  link.click();
}
