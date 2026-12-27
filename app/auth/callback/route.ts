import { NextResponse } from 'next/server';
import { getSupabase } from '@/lib/supabase/server';
export async function GET(request: Request) {
  const url = new URL(request.url);
  const code = url.searchParams.get('code');
  if (code) {
    const supabase = await getSupabase();
    const { error } = await supabase.auth.exchangeCodeForSession(code);
    if (!error) { const {data:{user}}=await supabase.auth.getUser(); const buyer=url.searchParams.get('next')==='/request'||user?.user_metadata.account_kind==='buyer'; return NextResponse.redirect(new URL(buyer?'/request':'/dashboard',url.origin)); }
  }
  return NextResponse.redirect(new URL('/login?error=confirmation', url.origin));
}
