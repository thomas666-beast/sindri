<script setup lang="ts">
import { computed, inject, ref, watch, type Ref } from 'vue';
import { RouterLink, RouterView, useRoute, useRouter } from 'vue-router';
import { useI18n } from 'vue-i18n';
import { useAuthStore } from '../stores/auth';
import NotificationsBell from '../components/NotificationsBell.vue';
import { useBrand } from '../composables/useBrand';

// Separate admin panel: own top bar + sidebar, mounted at /admin.
const brand = useBrand();
const { t } = useI18n();
const auth = useAuthStore();
const route = useRoute();
const router = useRouter();
const pageKey = inject<Ref<number>>('pageKey', ref(0));
const navOpen = ref(false);

const links = computed(() => [
  { label: t('admin_panel.dashboard'), to: '/admin', exact: true },
  { label: t('admin_panel.users'), to: '/admin/users' },
  { label: t('admin_panel.lookup'), to: '/admin/lookup' },
  { label: t('admin_panel.disputes'), to: '/admin/orders' },
  { label: t('admin_panel.withdrawals'), to: '/admin/withdrawals' },
  { label: t('admin_panel.tickets'), to: '/admin/tickets' },
  { label: t('admin_panel.transactions'), to: '/admin/transactions' },
  { label: t('admin_panel.settings'), to: '/admin/settings' },
]);

function isActive(to: string, exact?: boolean) {
  return exact ? route.path === to : route.path === to || route.path.startsWith(to + '/');
}

watch(() => route.fullPath, () => { navOpen.value = false; });

async function logout() {
  await auth.logout();
  router.push({ name: 'admin-login' });
}
</script>

<template>
  <div class="admin-shell">
    <header class="admin-top">
      <button class="hamburger" aria-label="menu" @click="navOpen = !navOpen">
        <span></span><span></span><span></span>
      </button>
      <RouterLink to="/admin" class="brand">
        <span class="brand-name">{{ brand.name }}</span>
        <span class="badge">{{ t('admin_panel.badge') }}</span>
      </RouterLink>
      <div class="spacer"></div>
      <RouterLink to="/welcome" class="top-link">{{ t('admin_panel.back_to_site') }}</RouterLink>
      <NotificationsBell />
      <span class="who">@{{ auth.user?.username }}</span>
      <button class="top-link danger" @click="logout">{{ t('common.logout') }}</button>
    </header>

    <aside class="admin-side" :class="{ open: navOpen }">
      <h3 class="side-heading">{{ t('admin_panel.heading') }}</h3>
      <nav>
        <RouterLink
          v-for="l in links"
          :key="l.to"
          :to="l.to"
          class="side-item"
          :class="{ active: isActive(l.to, l.exact) }"
        >
          {{ l.label }}
        </RouterLink>
      </nav>
    </aside>
    <div v-if="navOpen" class="scrim" @click="navOpen = false"></div>

    <main class="admin-main">
      <div class="admin-content">
        <RouterView :key="pageKey" />
      </div>
    </main>
  </div>
</template>

<style scoped>
.admin-shell {
  display: grid;
  grid-template-columns: 220px 1fr;
  grid-template-rows: 52px 1fr;
  grid-template-areas: 'top top' 'side main';
  height: 100vh;
  overflow: hidden;
  background: var(--bg);
}
.admin-top {
  grid-area: top;
  display: flex;
  align-items: center;
  gap: 0.9rem;
  padding: 0 1.25rem;
  background: #0a0d12;
  border-bottom: 1px solid var(--border);
}
.brand { display: flex; align-items: center; gap: 0.5rem; text-decoration: none; color: var(--text); font-weight: 600; }
.badge {
  font-size: 0.65rem;
  text-transform: uppercase;
  letter-spacing: 0.08em;
  color: var(--warning);
  border: 1px solid var(--warning);
  border-radius: var(--radius-sm);
  padding: 1px 6px;
}
.spacer { flex: 1; }
.top-link {
  color: var(--text-secondary);
  text-decoration: none;
  font-size: 0.8rem;
  background: none;
  border: none;
  cursor: pointer;
  font-family: inherit;
}
.top-link:hover { color: var(--text); }
.top-link.danger:hover { color: var(--danger); }
.who { color: var(--text-secondary); font-size: 0.8rem; }
.hamburger { display: none; background: none; border: none; cursor: pointer; padding: 4px; flex-direction: column; gap: 4px; }
.hamburger span { display: block; width: 18px; height: 2px; background: var(--text-secondary); }

.admin-side {
  grid-area: side;
  background: #0a0e14;
  border-right: 1px solid var(--border);
  padding: 1rem 0.5rem;
  overflow-y: auto;
}
.side-heading {
  color: var(--text-tertiary);
  font-size: 0.65rem;
  text-transform: uppercase;
  letter-spacing: 0.1em;
  margin: 0 0 0.5rem 0.75rem;
}
nav { display: flex; flex-direction: column; gap: 2px; }
.side-item {
  display: block;
  color: var(--text-secondary);
  text-decoration: none;
  font-size: 0.85rem;
  padding: 6px 0.75rem;
  border-radius: var(--radius-sm);
  position: relative;
}
.side-item:hover { color: var(--warning); background: rgba(255, 180, 84, 0.05); }
.side-item.active { color: var(--warning); background: rgba(255, 180, 84, 0.08); }
.side-item.active::before {
  content: '';
  position: absolute;
  left: 0; top: 6px; bottom: 6px;
  width: 2px;
  background: var(--warning);
}

.admin-main { grid-area: main; overflow-y: auto; min-width: 0; padding: 28px; }
.admin-content {
  background: rgba(10, 12, 16, 0.72);
  border: 1px solid var(--border);
  border-radius: var(--radius);
  padding: 28px;
  min-height: 100%;
  box-sizing: border-box;
}
.scrim { display: none; }

@media (max-width: 900px) {
  .admin-shell { grid-template-columns: 1fr; grid-template-areas: 'top' 'main'; }
  .hamburger { display: flex; }
  .who { display: none; }
  .admin-side {
    position: fixed;
    top: 52px; left: 0;
    width: 220px;
    height: calc(100vh - 52px);
    z-index: 20;
    transform: translateX(-100%);
    transition: transform 0.18s ease;
  }
  .admin-side.open { transform: translateX(0); }
  .scrim { display: block; position: fixed; inset: 52px 0 0 0; background: rgba(0,0,0,0.5); z-index: 19; }
  .admin-main { padding: 1rem; }
  .admin-content { padding: 1.25rem; }
}
</style>
