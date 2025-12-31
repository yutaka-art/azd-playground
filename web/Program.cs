var app = WebApplication.Create(args);

app.MapGet("/", () => "Hello from azd + App Service (container)!");
app.MapGet("/healthz", () => Results.Ok(new { ok = true }));

app.Run();
