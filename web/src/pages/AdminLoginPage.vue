<script setup lang="ts">
import { ref } from 'vue';
import { RouterLink, useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAuthStore } from '../stores/auth';
import { useBrand } from '../composables/useBrand';

// Login for the separate admin panel (/admin/login). Uses the same auth
// cookie as the main app; only accounts with is_admin may continue.
const brand = useBrand();
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const auth = useAuthStore();

const email = ref('');
const password = ref('');
const notAdmin = ref(false);

function target(): string {
  const r = route.query.redirect;
  return typeof r === 'string' && r.startsWith('/admin') && !r.startsWith('/admin/login') ? r : '/admin';
}

async function submit() {
  notAdmin.value = false;
  try {
    await auth.login(email.value, password.value);
  } catch {
    return; // error already in auth.error
  }
  if (!auth.user?.is_admin) {
    notAdmin.value = true;
    return;
  }
  router.replace(target());
}

async function switchAccount() {
  await auth.logout();
  notAdmin.value = false;
}
</script>

<template>
  <div class="wrap">
    <div class="card">
      <h1 class="heading">
        {{ brand.name }} <span class="badge">{{ t('admin_panel.badge') }}</span>
      </h1>

      <template v-if="auth.user && !auth.user.is_admin">
        <p class="err">! {{ t('admin_panel.not_admin', { user: auth.user.username }) }}</p>
        <div class="row">
          <button class="submit" @click="switchAccount">{{ t('admin_panel.switch_account') }}</button>
          <RouterLink to="/welcome" class="back">{{ t('admin_panel.back_to_site') }}</RouterLink>
        </div>
      </template>

      <form v-else @submit.prevent="submit" class="form">
        <label class="field">
          <span class="label">{{ t('common.email') }}</span>
          <input v-model="email" type="email" required autocomplete="email" />
        </label>
        <label class="field">
          <span class="label">{{ t('common.password') }}</span>
          <input v-model="password" type="password" required autocomplete="current-password" />
        </label>

        <p v-if="auth.error" class="err">! {{ auth.error }}</p>
        <p v-if="notAdmin" class="err">! {{ t('admin_panel.not_admin_short') }}</p>

        <button type="submit" :disabled="auth.loading" class="submit">
          {{ auth.loading ? t('common.loading') : `> ${t('admin_panel.login')}` }}
        </button>
      </form>

      <RouterLink to="/" class="back">← {{ t('admin_panel.back_to_site') }}</RouterLink>
    </div>
  </div>
</template>

<style scoped>
.wrap { min-height: 100vh; display: flex; align-items: center; justify-content: center; padding: 1rem; background: var(--bg); }
.card {
  width: 100%;
  max-width: 380px;
  background: var(--surface);
  border: 1px solid var(--border);
  border-top: 2px solid var(--warning);
  border-radius: var(--radius);
  padding: 2rem;
  display: flex;
  flex-direction: column;
  gap: 1rem;
}
.heading { margin: 0; font-size: 1.2rem; color: var(--text); display: flex; align-items: center; gap: 0.5rem; }
.badge {
  font-size: 0.65rem; text-transform: uppercase; letter-spacing: 0.08em;
  color: var(--warning); border: 1px solid var(--warning); border-radius: var(--radius-sm); padding: 1px 6px;
}
.form { display: flex; flex-direction: column; gap: 0.9rem; }
.field { display: flex; flex-direction: column; gap: 0.3rem; }
.label { color: var(--text-secondary); font-size: 0.75rem; }
.submit {
  background: rgba(255, 180, 84, 0.1);
  color: var(--warning);
  border: 1px solid var(--warning);
  border-radius: var(--radius-sm);
  padding: 0.55rem;
  font-family: inherit;
  font-weight: 600;
  cursor: pointer;
}
.submit:disabled { opacity: 0.6; cursor: default; }
.err { color: var(--danger); font-size: 0.8rem; margin: 0; }
.row { display: flex; gap: 1rem; align-items: center; }
.back { color: var(--text-secondary); font-size: 0.8rem; text-decoration: none; }
.back:hover { color: var(--text); }
</style>
