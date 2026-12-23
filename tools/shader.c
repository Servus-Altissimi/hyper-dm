#include <stdio.h>
#include <windows.h>

typedef struct { void *query, *add, *release; void *(WINAPI *data)(void *); SIZE_T(WINAPI *size)(void *); } Blob;
typedef HRESULT(WINAPI *Compile)(LPCWSTR, const void *, void *, LPCSTR, LPCSTR, UINT, UINT, void **, void **);

int main(int count, char **args) {
	Compile compile = (Compile)GetProcAddress(LoadLibraryA("d3dcompiler_47.dll"), "D3DCompileFromFile");
	WCHAR path[512];
	void *code = 0, *errors = 0;
	MultiByteToWideChar(0, 0, args[1], -1, path, 512);
	HRESULT result = compile(path, 0, (void *)1, "main", args[3], 0, 0, &code, &errors);
	if (errors)
		fprintf(stderr, "%s\n", (char *)(*(Blob **)errors)->data(errors));
	if (result)
		return 1;
	FILE *out = fopen(args[2], "wb");
	fwrite((*(Blob **)code)->data(code), 1, (*(Blob **)code)->size(code), out);
	return fclose(out);
}
