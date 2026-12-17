declare module "virtual:strings/*" {
  const table: Record<string, string | Record<string, string>>;
  export default table;
}
