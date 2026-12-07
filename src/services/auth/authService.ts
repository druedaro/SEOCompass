import { supabase } from '@/config/supabase';
import { sanitize } from '@/lib/sanitize';
import type { LoginFormData, RegisterFormData } from '@/types/schemas';
import type { UserRole } from '@/types/user';

export async function signUp(data: RegisterFormData) {
  const { data: authData, error: authError } = await supabase.auth.signUp({
    email: data.email,
    password: data.password,
    options: {
      data: {
        role: data.role,
        full_name: data.fullName,
      },
    },
  });

  if (authError) throw authError;
  if (!authData.user) throw new Error('User creation failed');

  const { data: existingProfile } = await supabase
    .from('profiles')
    .select('user_id')
    .eq('user_id', authData.user.id)
    .single();

  if (!existingProfile) {
    const { error: profileError } = await supabase
      .from('profiles')
      .insert({
        user_id: authData.user.id,
        email: data.email,
        role: data.role as UserRole,
        full_name: data.fullName,
      });

    if (profileError) throw profileError;
  } else {
    const { error: profileError } = await supabase
      .from('profiles')
      .update({
        role: data.role as UserRole,
        full_name: data.fullName,
      })
      .eq('user_id', authData.user.id);

    if (profileError) throw profileError;
  }

  return { user: authData.user, session: authData.session };
}

export async function signIn(data: LoginFormData) {
  const { data: authData, error } = await supabase.auth.signInWithPassword({
    email: data.email,
    password: data.password,
  });

  if (error) throw error;
  return { user: authData.user, session: authData.session };
}

export async function signInWithGoogle() {
  const { data, error } = await supabase.auth.signInWithOAuth({
    provider: 'google',
    options: {
      redirectTo: `${window.location.origin}/auth/callback`,
    },
  });

  if (error) throw error;
  return data;
}

export async function signOut() {
  const { error } = await supabase.auth.signOut();
  if (error) throw error;
}

export async function getSession() {
  const { data, error } = await supabase.auth.getSession();
  if (error) throw error;
  return data.session;
}

export async function getCurrentUser() {
  const { data, error } = await supabase.auth.getUser();
  if (error) throw error;
  return data.user;
}

export async function resetPassword(email: string) {
  const { error } = await supabase.auth.resetPasswordForEmail(email, {
    redirectTo: `${window.location.origin}/auth/reset-password`,
  });

  if (error) throw error;
}

export async function updatePassword(newPassword: string) {
  const { error } = await supabase.auth.updateUser({
    password: newPassword,
  });

  if (error) throw error;
}

export async function getOrCreateProfile(userId: string, email: string) {
  const currentUser = await getCurrentUser();
  if (!currentUser || currentUser.id !== userId) {
    throw new Error('Unauthorized profile access');
  }

  const { data: profile, error } = await supabase
    .from('profiles')
    .select('*')
    .eq('user_id', currentUser.id)
    .maybeSingle();

  if (!profile && !error) {
    const { data: newProfile, error: insertError } = await supabase
      .from('profiles')
      .insert({
        user_id: currentUser.id,
        email: currentUser.email || email,
      })
      .select()
      .single();

    if (insertError) throw insertError;
    return newProfile;
  }

  if (error) throw error;
  return profile;
}

export async function updateUserProfile(
  userId: string,
  updates: { role?: UserRole; full_name?: string }
) {
  const currentUser = await getCurrentUser();
  if (!currentUser || currentUser.id !== userId) {
    throw new Error('Unauthorized profile update');
  }

  const sanitizedUpdates: { role?: UserRole; full_name?: string } = {
    ...(updates.role !== undefined ? { role: updates.role } : {}),
    ...(updates.full_name !== undefined
      ? { full_name: (sanitize(updates.full_name) as string).trim() }
      : {}),
  };

  const { data, error } = await supabase
    .from('profiles')
    .update(sanitizedUpdates)
    .eq('user_id', currentUser.id)
    .select()
    .single();

  if (error) throw error;
  return data;
}
