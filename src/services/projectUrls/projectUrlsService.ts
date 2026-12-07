import { supabase } from '@/config/supabase';
import { isSafeHttpUrl, sanitize } from '@/lib/sanitize';
import type { ProjectUrl, CreateProjectUrlInput } from '@/types/projectUrl';

export type { ProjectUrl, CreateProjectUrlInput };

export async function getProjectUrls(projectId: string): Promise<ProjectUrl[]> {
  const { data, error } = await supabase
    .from('project_urls')
    .select('*')
    .eq('project_id', projectId)
    .order('created_at', { ascending: false });

  if (error) throw new Error(`Failed to fetch project URLs: ${error.message}`);
  return data || [];
}

export async function addProjectUrl(input: CreateProjectUrlInput): Promise<ProjectUrl> {
  if (!isSafeHttpUrl(input.url)) {
    throw new Error('Invalid URL format: only http:// and https:// URLs are allowed');
  }

  const sanitizedLabel =
    typeof input.label === 'string' && input.label.trim()
      ? (sanitize(input.label.trim()) as string)
      : null;

  const { data, error } = await supabase
    .from('project_urls')
    .insert({
      project_id: input.project_id,
      url: input.url.trim(),
      label: sanitizedLabel,
    })
    .select()
    .single();

  if (error) {
    if (error.message.includes('duplicate key')) {
      throw new Error('This URL already exists in the project');
    }
    if (error.message.includes('45')) {
      throw new Error('Project URL limit reached (45 URLs maximum)');
    }
    throw new Error(`Failed to add project URL: ${error.message}`);
  }

  return data;
}

export async function deleteProjectUrl(urlId: string): Promise<void> {
  const { error } = await supabase
    .from('project_urls')
    .delete()
    .eq('id', urlId);

  if (error) throw new Error(`Failed to delete project URL: ${error.message}`);
}

export async function updateProjectUrl(
  urlId: string,
  updates: { label?: string; url?: string }
): Promise<ProjectUrl> {
  if (updates.url !== undefined && !isSafeHttpUrl(updates.url)) {
    throw new Error('Invalid URL format: only http:// and https:// URLs are allowed');
  }

  const sanitizedUpdates: { label?: string; url?: string } = {
    ...(updates.url !== undefined ? { url: updates.url.trim() } : {}),
    ...(updates.label !== undefined ? { label: sanitize(updates.label) as string } : {}),
  };

  const { data, error } = await supabase
    .from('project_urls')
    .update(sanitizedUpdates)
    .eq('id', urlId)
    .select()
    .single();

  if (error) throw new Error(`Failed to update project URL: ${error.message}`);
  return data;
}

export async function getProjectUrlById(urlId: string): Promise<ProjectUrl | null> {
  const { data, error } = await supabase
    .from('project_urls')
    .select('*')
    .eq('id', urlId)
    .single();

  if (error) {
    if (error.code === 'PGRST116') return null;
    throw new Error(`Failed to fetch project URL: ${error.message}`);
  }

  return data;
}
