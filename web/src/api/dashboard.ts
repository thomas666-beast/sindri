import { api } from '../api';

export interface DashboardStats {
  /** legacy single number (sum across currencies, kept for compatibility) */
  total_earned: number;
  /** earnings per currency, after fees */
  earned_by_currency?: { currency_code: string; amount: number }[];
  active_orders: number;
  pending_withdrawals: number;
  active_products: number;
}

export async function getStats(): Promise<DashboardStats> {
  const { data } = await api.get<{ data: DashboardStats }>('/dashboard/stats');
  return data.data;
}
