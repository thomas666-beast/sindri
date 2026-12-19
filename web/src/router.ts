import { createRouter, createWebHistory } from 'vue-router';
import { useAuthStore } from './stores/auth';

const APP_NAME: string = import.meta.env.VITE_APP_BRAND_NAME || 'App';

declare module 'vue-router' {
  interface RouteMeta {
    public?: boolean;
    admin?: boolean;
    /** 'admin' = admin panel layout, 'bare' = no chrome, default = user app */
    layout?: 'admin' | 'bare';
    /** Page title shown in the browser tab */
    title?: string;
  }
}

export const router = createRouter({
  history: createWebHistory(),
  routes: [
    // ── Admin panel: separate layout at /admin, own login at /admin/login ──
    {
      path: '/admin/login',
      name: 'admin-login',
      component: () => import('./pages/AdminLoginPage.vue'),
      meta: { public: true, layout: 'bare', title: 'Admin Login' },
    },
    {
      path: '/admin',
      component: () => import('./layouts/AdminLayout.vue'),
      meta: { admin: true, layout: 'admin', title: 'Admin' },
      children: [
        { path: 'withdrawals', name: 'admin-withdrawals', component: () => import('./pages/AdminWithdrawalsPage.vue'), meta: { title: 'Admin · Withdrawals' } },
        { path: '', name: 'admin', component: () => import('./pages/AdminDashboardPage.vue'), meta: { title: 'Admin · Dashboard' } },
        { path: 'users', name: 'admin-users', component: () => import('./pages/AdminPage.vue'), meta: { title: 'Admin · Users' } },
        { path: 'tickets', name: 'admin-tickets', component: () => import('./pages/AdminTicketsPage.vue'), meta: { title: 'Admin · Tickets' } },
        { path: 'users/:id', name: 'admin-user', component: () => import('./pages/AdminUserDetailPage.vue'), meta: { title: 'Admin · User' } },
        { path: 'tickets/:id', name: 'admin-ticket', component: () => import('./pages/AdminTicketDetailPage.vue'), meta: { title: 'Admin · Ticket' } },
        { path: 'orders', name: 'admin-orders', component: () => import('./pages/AdminOrdersPage.vue'), meta: { title: 'Admin · Orders' } },
        { path: 'lookup', name: 'admin-lookup', component: () => import('./pages/AdminOrderLookupPage.vue'), meta: { title: 'Admin · Order Lookup' } },
        { path: 'transactions', name: 'admin-transactions', component: () => import('./pages/AdminTransactionsPage.vue'), meta: { title: 'Admin · Transactions' } },
        { path: 'settings', name: 'admin-settings', component: () => import('./pages/AdminSettingsPage.vue'), meta: { title: 'Admin · Settings' } },
      ],
    },
    {
      path: '/welcome',
      name: 'welcome',
      component: () => import('./pages/WelcomePage.vue'),
      meta: { public: false, title: 'Welcome' }, // Requires login
    },

    { path: '/', name: 'home', component: () => import('./pages/HomePage.vue'), meta: { public: true, title: 'Home' } },
    {
      path: '/login',
      name: 'login',
      component: () => import('./pages/LoginPage.vue'),
      meta: { public: true, title: 'Login' },
    },
    {
      path: '/wallet',
      name: 'wallet',
      component: () => import('./pages/WalletPage.vue'),
      meta: { title: 'Wallet' },
    },
    {
      path: '/products',
      name: 'products',
      component: () => import('./pages/ProductsPage.vue'),
      meta: { public: true, title: 'Products' },
    },
    {
      path: '/products/new',
      name: 'products-new',
      component: () => import('./pages/ProductNewPage.vue'),
      meta: { title: 'New Product' },
    },
    {
      path: '/products/:id',
      name: 'product-detail',
      component: () => import('./pages/ProductDetailPage.vue'),
      meta: { public: true, title: 'Product' },
    },
    {
      path: '/orders',
      name: 'orders',
      component: () => import('./pages/OrdersPage.vue'),
      meta: { title: 'Orders' },
    },
    {
      path: '/orders/:id',
      name: 'order-detail',
      component: () => import('./pages/OrderDetailPage.vue'),
      meta: { title: 'Order' },
    },
    {
      path: '/register',
      name: 'register',
      component: () => import('./pages/RegisterPage.vue'),
      meta: { public: true, title: 'Register' },
    },
    {
      path: '/invoices',
      name: 'invoices',
      component: () => import('./pages/InvoicesPage.vue'),
      meta: { title: 'Invoices' },
    },
    {
      path: '/invoices/new',
      name: 'invoices-new',
      component: () => import('./pages/InvoiceNewPage.vue'),
      meta: { title: 'New Invoice' },
    },
    {
      path: '/invoices/:id',
      name: 'invoice-detail',
      component: () => import('./pages/InvoiceDetailPage.vue'),
      meta: { title: 'Invoice' },
    },
    {
      path: '/chat',
      name: 'chat',
      component: () => import('./pages/ChatPage.vue'),
      meta: { title: 'Chat' },
    },
    {
      path: '/profile',
      name: 'profile',
      component: () => import('./pages/ProfilePage.vue'),
      meta: { title: 'Profile' },
    },
    {
      path: '/u/:username',
      name: 'public-profile',
      component: () => import('./pages/PublicProfilePage.vue'),
      meta: { public: true, title: 'Profile' },
    },
    {
      path: '/my-products',
      name: 'my-products',
      component: () => import('./pages/MyProductsPage.vue'),
      meta: { title: 'My Products' },
    },
    {
      path: '/products/:id/edit',
      name: 'product-edit',
      component: () => import('./pages/ProductEditPage.vue'),
      meta: { title: 'Edit Product' },
    },
    {
      path: '/tickets',
      name: 'tickets',
      component: () => import('./pages/TicketsPage.vue'),
      meta: { title: 'Tickets' },
    },
    {
      path: '/tickets/:id',
      name: 'ticket-detail',
      component: () => import('./pages/TicketDetailPage.vue'),
      meta: { title: 'Ticket' },
    },
    {
      path: '/geeks',
      name: 'geeks',
      component: () => import('./pages/GeeksPage.vue'),
      meta: { public: true, title: 'Geeks' },
    },
    {
      path: '/notifications',
      name: 'notifications',
      component: () => import('./pages/NotificationsPage.vue'),
      meta: { title: 'Notifications' },
    },
    {
      path: '/dashboard',
      name: 'dashboard',
      component: () => import('./pages/DashboardPage.vue'),
      meta: { title: 'Dashboard' },
    },
  ],
});

router.beforeEach(async (to) => {
  const auth = useAuthStore();

  // Wait for the initial /me call to complete before deciding.
  if (!auth.initialized) {
    await auth.refresh();
  }

  if (to.meta.admin) {
    // Admin area: its own login page, and admins only.
    if (!auth.user || !auth.user.is_admin) {
      return { name: 'admin-login', query: { redirect: to.fullPath } };
    }
    return;
  }
  if (to.name === 'admin-login' && auth.user?.is_admin) {
    return { name: 'admin' };
  }

  if (!auth.user && !to.meta.public) {
    return { name: 'login' };
  }
  if (auth.user && (to.name === 'login' || to.name === 'register')) {
    return { name: 'home' };
  }
});

// Set the tab title after each successful navigation
router.afterEach((to, _from, failure) => {
  if (failure) return;
  const title = [...to.matched].reverse().find((r) => r.meta?.title)?.meta.title;
  document.title = title ? `${title} · ${APP_NAME}` : APP_NAME;
});
