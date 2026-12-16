export const OWNER_TENANT_SLUG = "owner";

export function isOwnerTenant(tenant) {
  return tenant?.slug === OWNER_TENANT_SLUG;
}

export function whiteLabelOwnedSurfaces(tenant) {
  const owner = isOwnerTenant(tenant);
  return {
    content: owner,
    knowledge: owner,
  };
}

export function coachingName(tenant, configuredName, fallback) {
  const name = configuredName?.trim() || fallback;
  if (isOwnerTenant(tenant) && /^(coach app|train\s*with\s*slim)$/i.test(name)) {
    return "TrainWithSlim";
  }
  return name;
}
