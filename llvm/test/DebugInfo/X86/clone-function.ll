; RUN: opt -S -passes="ipsccp<func-spec>" -funcspec-for-literal-constant=true \
; RUN:     -force-specialization < %s -o %t
; RUN: FileCheck %s < %t --implicit-check-not="base_f{{.*}}DISPFlagDefinition"
; RUN: opt -passes=verify %t -disable-output -auto-upgrade-debug-info=false

; Check that when a function ("foo") is cloned, local types are cloned along
; with their content.
; "isccp<func-spec>" is run for the sole purpose of triggering "foo" function
; cloning.

; Derived from the following C++ snippet:
;
; void external();
; __attribute__((always_inline)) void f() {
;   struct Keep {
;     int w;
;
;     void keep_f() {}
;   } keep_var;
;   Keep *ptr_to_keep = nullptr;
;   external();
; }
; void foo(int x) {
;   f();
;   struct Base {
;     virtual void base_f() = 0;
;     virtual ~Base() = default;
;   };
;   struct LocalType : Base {
;     struct NestedType {
;       struct InnerType {
;         int z;
;
;         void inner_f() {}
;       } si;
;
;       void nested_f() {}
;     } sn;
;
;     void local_f() {}
;     void base_f() override {}
;   } sl;
;   LocalType::NestedType *ptr_to_cloned;
; }
; void bar() { foo(0); }

; Inlined function:
; CHECK: define dso_local void @_Z1fv({{.*}} !dbg ![[F_SP:[0-9]+]]
; CHECK:    #dbg_declare(ptr %keep_var, ![[KEEP_VAR:[0-9]+]],
; CHECK:    #dbg_declare(ptr %ptr_to_keep, ![[PTR_TO_KEEP:[0-9]+]],

; Original function:
; CHECK: define {{.*}} void @_Z3fooi({{.*}} !dbg ![[FOO_SP_ORIG:[0-9]+]]
; CHECK:    #dbg_declare(ptr poison, ![[KEEP_VAR]],
; CHECK:    #dbg_declare(ptr {{.*}}, ![[PTR_TO_KEEP]],
; CHECK:    #dbg_declare(ptr %sl, ![[SL_ORIG:[0-9]+]],
; CHECK:    #dbg_declare(ptr %ptr_to_cloned, ![[PTR_TO_CLONED_ORIG:[0-9]+]],

; Cloned function:
; CHECK: define {{.*}} void @_Z3fooi.specialized.1({{.*}} !dbg ![[FOO_SP_COPY:[0-9]+]]
; CHECK:    #dbg_declare(ptr poison, ![[KEEP_VAR]],
; CHECK:    #dbg_declare(ptr {{.*}}, ![[PTR_TO_KEEP]],
; CHECK:    #dbg_declare(ptr %sl, ![[SL_COPY:[0-9]+]],
; CHECK:    #dbg_declare(ptr %ptr_to_cloned, ![[PTR_TO_CLONED_COPY:[0-9]+]],

; Inlined function type should not be cloned, as well as type elements.
; CHECK-DAG: ![[F_SP]] = distinct !DISubprogram(name: "f", {{.*}}, retainedNodes: ![[F_SP_RN:[0-9]+]])
; CHECK-DAG: ![[F_SP_RN]] = !{![[KEEP:[0-9]+]]}
; CHECK-DAG: ![[KEEP]] = distinct !DICompositeType({{.*}}, name: "Keep", scope: ![[F_SP]], {{.*}}, elements: ![[KEEP_ELTS:[0-9]+]])
; CHECK-DAG: ![[KEEP_ELTS]] = !{![[KEEP_W:[0-9]+]], ![[KEEP_F:[0-9]+]]}
; CHECK-DAG: ![[KEEP_W]] = !DIDerivedType(tag: DW_TAG_member, name: "w", scope: ![[KEEP]],
; CHECK-DAG: ![[KEEP_F]] = !DISubprogram(name: "keep_f", scope: ![[KEEP]],

; Inlined function variable should not be cloned.
; CHECK-DAG: ![[KEEP_VAR]] = !DILocalVariable(name: "keep_var", scope: ![[F_SP]], {{.*}}, type: ![[KEEP]])

; Scopeless type derived from a local non-cloned type should not be cloned either.
; CHECK-DAG: ![[PTR_TO_KEEP]] = !DILocalVariable(name: "ptr_to_keep", scope: ![[F_SP]], {{.*}}, type: ![[KEPT_DERIVED_TYPE:[0-9]+]])
; CHECK-DAG: ![[KEPT_DERIVED_TYPE]] = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: ![[KEEP]],

; Original function DISubprogram:
; CHECK-DAG: ![[FOO_SP_ORIG]] = distinct !DISubprogram(name: "foo", {{.*}}, retainedNodes: ![[FOO_SP_RN_ORIG:[0-9]+]])
; CHECK-DAG: ![[FOO_SP_RN_ORIG]] = !{![[LOCAL_TYPE_ORIG:[0-9]+]],

; Cloned function DISubprogram:
; CHECK-DAG: ![[FOO_SP_COPY]] = distinct !DISubprogram(name: "foo", {{.*}}, retainedNodes: ![[FOO_SP_RN_COPY:[0-9]+]])
; CHECK-DAG: ![[FOO_SP_RN_COPY]] = !{![[LOCAL_TYPE_COPY:[0-9]+]],

; Local type declaration should be cloned along with its member function and
; variable elements, transitively:
; CHECK-DAG: ![[SL_ORIG]] = !DILocalVariable(name: "sl", scope: ![[FOO_SP_ORIG]], {{.*}}, type: ![[LOCAL_TYPE_ORIG]])
; CHECK-DAG: ![[SL_COPY]] = !DILocalVariable(name: "sl", scope: ![[FOO_SP_COPY]], {{.*}}, type: ![[LOCAL_TYPE_COPY]])
; CHECK-DAG: ![[LOCAL_TYPE_ORIG]] = distinct !DICompositeType({{.*}}, name: "LocalType", scope: ![[FOO_SP_ORIG]], {{.*}}, elements: ![[LOCAL_TYPE_ELTS_ORIG:[0-9]+]],
; CHECK-DAG: ![[LOCAL_TYPE_COPY]] = distinct !DICompositeType({{.*}}, name: "LocalType", scope: ![[FOO_SP_COPY]], {{.*}}, elements: ![[LOCAL_TYPE_ELTS_COPY:[0-9]+]],
; CHECK-DAG: ![[LOCAL_TYPE_ELTS_ORIG]] = !{![[LOCAL_TYPE_INH_ORIG:[0-9]+]], ![[SN_ORIG:[0-9]+]], ![[LOCAL_F_ORIG:[0-9]+]], ![[BASE_F_ORIG:[0-9]+]]}
; CHECK-DAG: ![[LOCAL_TYPE_ELTS_COPY]] = !{![[LOCAL_TYPE_INH_COPY:[0-9]+]], ![[SN_COPY:[0-9]+]], ![[LOCAL_F_COPY:[0-9]+]], ![[BASE_F_COPY:[0-9]+]]}
; CHECK-DAG: ![[LOCAL_F_ORIG]] = !DISubprogram(name: "local_f", scope: ![[LOCAL_TYPE_ORIG]],
; CHECK-DAG: ![[LOCAL_F_COPY]] = !DISubprogram(name: "local_f", scope: ![[LOCAL_TYPE_COPY]],
; CHECK-DAG: ![[LOCAL_TYPE_INH_ORIG]] = !DIDerivedType(tag: DW_TAG_inheritance, scope: ![[LOCAL_TYPE_ORIG]],
; CHECK-DAG: ![[LOCAL_TYPE_INH_COPY]] = !DIDerivedType(tag: DW_TAG_inheritance, scope: ![[LOCAL_TYPE_COPY]],
; CHECK-DAG: ![[SN_ORIG]] = !DIDerivedType(tag: DW_TAG_member, name: "sn", scope: ![[LOCAL_TYPE_ORIG]], {{.*}}, baseType: ![[NESTED_TYPE_ORIG:[0-9]+]],
; CHECK-DAG: ![[SN_COPY]] = !DIDerivedType(tag: DW_TAG_member, name: "sn", scope: ![[LOCAL_TYPE_COPY]], {{.*}}, baseType: ![[NESTED_TYPE_COPY:[0-9]+]],

; CHECK-DAG: ![[NESTED_TYPE_ORIG]] = distinct !DICompositeType({{.*}}, name: "NestedType", scope: ![[LOCAL_TYPE_ORIG]], {{.*}}, elements: ![[NESTED_TYPE_ELTS_ORIG:[0-9]+]])
; CHECK-DAG: ![[NESTED_TYPE_COPY]] = distinct !DICompositeType({{.*}}, name: "NestedType", scope: ![[LOCAL_TYPE_COPY]], {{.*}}, elements: ![[NESTED_TYPE_ELTS_COPY:[0-9]+]])
; CHECK-DAG: ![[NESTED_TYPE_ELTS_ORIG]] = !{![[SI_ORIG:[0-9]+]], ![[NESTED_F_ORIG:[0-9]+]]}
; CHECK-DAG: ![[NESTED_TYPE_ELTS_COPY]] = !{![[SI_COPY:[0-9]+]], ![[NESTED_F_COPY:[0-9]+]]}
; CHECK-DAG: ![[NESTED_F_ORIG]] = !DISubprogram(name: "nested_f", scope: ![[NESTED_TYPE_ORIG]],
; CHECK-DAG: ![[NESTED_F_COPY]] = !DISubprogram(name: "nested_f", scope: ![[NESTED_TYPE_COPY]],
; CHECK-DAG: ![[SI_ORIG]] = !DIDerivedType(tag: DW_TAG_member, name: "si", scope: ![[NESTED_TYPE_ORIG]], {{.*}}, baseType: ![[INNER_TYPE_ORIG:[0-9]+]],
; CHECK-DAG: ![[SI_COPY]] = !DIDerivedType(tag: DW_TAG_member, name: "si", scope: ![[NESTED_TYPE_COPY]], {{.*}}, baseType: ![[INNER_TYPE_COPY:[0-9]+]],

; CHECK-DAG: ![[INNER_TYPE_ORIG]] = distinct !DICompositeType({{.*}}, name: "InnerType", scope: ![[NESTED_TYPE_ORIG]], {{.*}}, elements: ![[INNER_TYPE_ELTS_ORIG:[0-9]+]])
; CHECK-DAG: ![[INNER_TYPE_COPY]] = distinct !DICompositeType({{.*}}, name: "InnerType", scope: ![[NESTED_TYPE_COPY]], {{.*}}, elements: ![[INNER_TYPE_ELTS_COPY:[0-9]+]])
; CHECK-DAG: ![[INNER_TYPE_ELTS_ORIG]] = !{![[Z_ORIG:[0-9]+]], ![[INNER_F_ORIG:[0-9]+]]}
; CHECK-DAG: ![[INNER_TYPE_ELTS_COPY]] = !{![[Z_COPY:[0-9]+]], ![[INNER_F_COPY:[0-9]+]]}
; CHECK-DAG: ![[INNER_F_ORIG]] = !DISubprogram(name: "inner_f", scope: ![[INNER_TYPE_ORIG]],
; CHECK-DAG: ![[INNER_F_COPY]] = !DISubprogram(name: "inner_f", scope: ![[INNER_TYPE_COPY]],
; CHECK-DAG: ![[Z_ORIG]] = !DIDerivedType(tag: DW_TAG_member, name: "z", scope: ![[INNER_TYPE_ORIG]],
; CHECK-DAG: ![[Z_COPY]] = !DIDerivedType(tag: DW_TAG_member, name: "z", scope: ![[INNER_TYPE_COPY]],

; LocalType::base_f() declaration should be cloned, while only single
; definition exists (--implicit-check-not checks for possible extra
; definitions).
; CHECK-DAG: ![[BASE_F_ORIG]] = !DISubprogram(name: "base_f", scope: ![[LOCAL_TYPE_ORIG]]
; CHECK-DAG: ![[BASE_F_COPY]] = !DISubprogram(name: "base_f", scope: ![[LOCAL_TYPE_COPY]]
; CHECK-DAG: ![[BASE_F_DEF:[0-9]+]] = distinct !DISubprogram(name: "base_f", {{.*}}, scope: ![[LOCAL_TYPE_ORIG]],{{.*}}DISPFlagDefinition

; Derived type which base type is cloned (pointer to LocalType::NestedType)
; should be cloned too (even though it is scopeless).
; CHECK-DAG: ![[PTR_TO_CLONED_ORIG]] = !DILocalVariable(name: "ptr_to_cloned", scope: ![[FOO_SP_ORIG]], {{.*}}, type: ![[PTR_TYPE_ORIG:[0-9]+]])
; CHECK-DAG: ![[PTR_TO_CLONED_COPY]] = !DILocalVariable(name: "ptr_to_cloned", scope: ![[FOO_SP_COPY]], {{.*}}, type: ![[PTR_TYPE_COPY:[0-9]+]])
; CHECK-DAG: ![[PTR_TYPE_ORIG]] = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: ![[NESTED_TYPE_ORIG]],
; CHECK-DAG: ![[PTR_TYPE_COPY]] = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: ![[NESTED_TYPE_COPY]],

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%struct.Keep = type { i32 }
%struct.LocalType = type <{ %struct.Base, %"struct.foo(int)::LocalType::NestedType", [4 x i8] }>
%struct.Base = type { ptr }
%"struct.foo(int)::LocalType::NestedType" = type { %"struct.foo(int)::LocalType::NestedType::InnerType" }
%"struct.foo(int)::LocalType::NestedType::InnerType" = type { i32 }

@_ZTVZ3fooiE9LocalType = internal constant { [5 x ptr] } { [5 x ptr] [ptr null, ptr @_ZTIZ3fooiE9LocalType, ptr @_ZZ3fooiEN9LocalType6base_fEv, ptr @_ZZ3fooiEN9LocalTypeD2Ev, ptr @_ZZ3fooiEN9LocalTypeD0Ev] }, align 8, !dbg !0
@_ZTIZ3fooiE9LocalType = internal constant { ptr, ptr, ptr } { ptr getelementptr inbounds (i8, ptr @_ZTVN10__cxxabiv120__si_class_type_infoE, i64 16), ptr @_ZTSZ3fooiE9LocalType, ptr @_ZTIZ3fooiE4Base }, align 8
@_ZTVN10__cxxabiv120__si_class_type_infoE = external global [0 x ptr]
@_ZTSZ3fooiE9LocalType = internal constant [18 x i8] c"Z3fooiE9LocalType\00", align 1
@_ZTIZ3fooiE4Base = internal constant { ptr, ptr } { ptr getelementptr inbounds (i8, ptr @_ZTVN10__cxxabiv117__class_type_infoE, i64 16), ptr @_ZTSZ3fooiE4Base }, align 8
@_ZTVN10__cxxabiv117__class_type_infoE = external global [0 x ptr]
@_ZTSZ3fooiE4Base = internal constant [13 x i8] c"Z3fooiE4Base\00", align 1
@_ZTVZ3fooiE4Base = internal constant { [5 x ptr] } { [5 x ptr] [ptr null, ptr @_ZTIZ3fooiE4Base, ptr @__cxa_pure_virtual, ptr @_ZZ3fooiEN4BaseD2Ev, ptr @_ZZ3fooiEN4BaseD0Ev] }, align 8, !dbg !5

; Function Attrs: alwaysinline mustprogress uwtable
define dso_local void @_Z1fv() #0 !dbg !59 {
entry:
  %keep_var = alloca %struct.Keep, align 4
  %ptr_to_keep = alloca ptr, align 8
    #dbg_declare(ptr %keep_var, !70, !DIExpression(), !71)
    #dbg_declare(ptr %ptr_to_keep, !72, !DIExpression(), !74)
  store ptr null, ptr %ptr_to_keep, align 8, !dbg !74
  call void @_Z8externalv(), !dbg !75
  ret void, !dbg !76
}

declare void @_Z8externalv() #1

; Function Attrs: mustprogress noinline optnone uwtable
define dso_local void @_Z3fooi(i32 noundef %x) #2 !dbg !11 {
entry:
  %ptr_to_keep.i = alloca ptr, align 8
  %x.addr = alloca i32, align 4
  %sl = alloca %struct.LocalType, align 8
  %ptr_to_cloned = alloca ptr, align 8
  store i32 %x, ptr %x.addr, align 4
    #dbg_declare(ptr %x.addr, !77, !DIExpression(), !78)
    #dbg_declare(ptr poison, !70, !DIExpression(), !79)
    #dbg_declare(ptr %ptr_to_keep.i, !72, !DIExpression(), !81)
  store ptr null, ptr %ptr_to_keep.i, align 8, !dbg !81
  call void @_Z8externalv(), !dbg !82
    #dbg_declare(ptr %sl, !83, !DIExpression(), !84)
  call void @_ZZ3fooiEN9LocalTypeC2Ev(ptr noundef nonnull align 8 dereferenceable(12) %sl) #6, !dbg !84
    #dbg_declare(ptr %ptr_to_cloned, !85, !DIExpression(), !87)
  ret void, !dbg !88
}

; Function Attrs: likely_module_local mustprogress noinline nounwind optnone uwtable
define internal void @_ZZ3fooiEN9LocalTypeC2Ev(ptr noundef nonnull align 8 dereferenceable(12) %this) unnamed_addr #3 align 2 !dbg !89 {
entry:
  %this.addr = alloca ptr, align 8
  store ptr %this, ptr %this.addr, align 8
    #dbg_declare(ptr %this.addr, !92, !DIExpression(), !94)
  %this1 = load ptr, ptr %this.addr, align 8
  call void @_ZZ3fooiEN4BaseC2Ev(ptr noundef nonnull align 8 dereferenceable(8) %this1) #6, !dbg !95
  store ptr getelementptr inbounds inrange(-16, 24) (i8, ptr @_ZTVZ3fooiE9LocalType, i64 16), ptr %this1, align 8, !dbg !95
  %sn = getelementptr inbounds nuw %struct.LocalType, ptr %this1, i32 0, i32 1, !dbg !95
  ret void, !dbg !95
}

; Function Attrs: mustprogress noinline optnone uwtable
define dso_local void @_Z3barv() #2 !dbg !96 {
entry:
  call void @_Z3fooi(i32 noundef 0), !dbg !97
  ret void, !dbg !98
}

; Function Attrs: likely_module_local mustprogress noinline nounwind optnone uwtable
define internal void @_ZZ3fooiEN4BaseC2Ev(ptr noundef nonnull align 8 dereferenceable(8) %this) unnamed_addr #3 align 2 !dbg !99 {
entry:
  %this.addr = alloca ptr, align 8
  store ptr %this, ptr %this.addr, align 8
    #dbg_declare(ptr %this.addr, !101, !DIExpression(), !103)
  %this1 = load ptr, ptr %this.addr, align 8
  store ptr getelementptr inbounds inrange(-16, 24) (i8, ptr @_ZTVZ3fooiE4Base, i64 16), ptr %this1, align 8, !dbg !104
  ret void, !dbg !104
}

; Function Attrs: likely_module_local mustprogress noinline nounwind optnone uwtable
define internal void @_ZZ3fooiEN9LocalType6base_fEv(ptr noundef nonnull align 8 dereferenceable(12) %this) unnamed_addr #3 align 2 !dbg !105 {
entry:
  %this.addr = alloca ptr, align 8
  store ptr %this, ptr %this.addr, align 8
    #dbg_declare(ptr %this.addr, !106, !DIExpression(), !107)
  %this1 = load ptr, ptr %this.addr, align 8
  ret void, !dbg !108
}

; Function Attrs: likely_module_local mustprogress noinline nounwind optnone uwtable
define internal void @_ZZ3fooiEN9LocalTypeD2Ev(ptr noundef nonnull align 8 dead_on_return(12) dereferenceable(12) %this) unnamed_addr #3 align 2 !dbg !109 {
entry:
  %this.addr = alloca ptr, align 8
  store ptr %this, ptr %this.addr, align 8
    #dbg_declare(ptr %this.addr, !111, !DIExpression(), !112)
  %this1 = load ptr, ptr %this.addr, align 8
  call void @_ZZ3fooiEN4BaseD2Ev(ptr noundef nonnull align 8 dead_on_return(8) dereferenceable(8) %this1) #6, !dbg !113
  ret void, !dbg !115
}

; Function Attrs: likely_module_local mustprogress noinline nounwind optnone uwtable
define internal void @_ZZ3fooiEN9LocalTypeD0Ev(ptr noundef nonnull align 8 dereferenceable(12) %this) unnamed_addr #3 align 2 !dbg !116 {
entry:
  %this.addr = alloca ptr, align 8
  store ptr %this, ptr %this.addr, align 8
    #dbg_declare(ptr %this.addr, !117, !DIExpression(), !118)
  %this1 = load ptr, ptr %this.addr, align 8
  call void @_ZZ3fooiEN9LocalTypeD2Ev(ptr noundef nonnull align 8 dead_on_return(12) dereferenceable(12) %this1) #6, !dbg !119
  call void @_ZdlPvm(ptr allocptr noundef %this1, i64 noundef 16) #7, !dbg !119
  ret void, !dbg !119
}

declare void @__cxa_pure_virtual() unnamed_addr

; Function Attrs: likely_module_local mustprogress noinline nounwind optnone uwtable
define internal void @_ZZ3fooiEN4BaseD2Ev(ptr noundef nonnull align 8 dead_on_return(8) dereferenceable(8) %this) unnamed_addr #3 align 2 !dbg !120 {
entry:
  %this.addr = alloca ptr, align 8
  store ptr %this, ptr %this.addr, align 8
    #dbg_declare(ptr %this.addr, !121, !DIExpression(), !122)
  %this1 = load ptr, ptr %this.addr, align 8
  ret void, !dbg !123
}

; Function Attrs: likely_module_local mustprogress noinline nounwind optnone uwtable
define internal void @_ZZ3fooiEN4BaseD0Ev(ptr noundef nonnull align 8 dereferenceable(8) %this) unnamed_addr #3 align 2 !dbg !124 {
entry:
  %this.addr = alloca ptr, align 8
  store ptr %this, ptr %this.addr, align 8
    #dbg_declare(ptr %this.addr, !125, !DIExpression(), !126)
  %this1 = load ptr, ptr %this.addr, align 8
  call void @llvm.trap(), !dbg !127
  unreachable, !dbg !127
}

; Function Attrs: cold noreturn nounwind memory(inaccessiblemem: write)
declare void @llvm.trap() #4

; Function Attrs: nobuiltin nounwind
declare void @_ZdlPvm(ptr allocptr noundef, i64 noundef) #5

attributes #0 = { alwaysinline mustprogress uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #1 = { "frame-pointer"="all" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #2 = { mustprogress noinline optnone uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #3 = { likely_module_local mustprogress noinline nounwind optnone uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #4 = { cold noreturn nounwind memory(inaccessiblemem: write) }
attributes #5 = { nobuiltin nounwind "frame-pointer"="all" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
attributes #6 = { nounwind }
attributes #7 = { builtin nounwind allockind("free") "alloc-family"="_Znwm" }

!llvm.dbg.cu = !{!2}
!llvm.module.flags = !{!51, !52, !53, !54, !55, !56, !57}
!llvm.ident = !{!58}

!0 = !DIGlobalVariableExpression(var: !1, expr: !DIExpression())
!1 = distinct !DIGlobalVariable(name: "__clang_vtable", linkageName: "_ZTVZ3fooiE9LocalType", scope: !2, file: !7, type: !8, isLocal: true, isDefinition: true, declaration: !50, align: 64)
!2 = distinct !DICompileUnit(language: DW_LANG_C_plus_plus_14, file: !3, producer: "clang version 24.0.0git", isOptimized: false, runtimeVersion: 0, emissionKind: FullDebug, globals: !4, splitDebugInlining: false, nameTableKind: None)
!3 = !DIFile(filename: "/home/vlad/llvm/llvm-project/test.cpp", directory: "/home/vlad/llvm/build/native", checksumkind: CSK_MD5, checksum: "5f6c3fcbfde22533f80ccce6b56d3301")
!4 = !{!0, !5}
!5 = !DIGlobalVariableExpression(var: !6, expr: !DIExpression())
!6 = distinct !DIGlobalVariable(name: "__clang_vtable", linkageName: "_ZTVZ3fooiE4Base", scope: !2, file: !7, type: !8, isLocal: true, isDefinition: true, declaration: !9, align: 64)
!7 = !DIFile(filename: "llvm-project/test.cpp", directory: "/home/vlad/llvm", checksumkind: CSK_MD5, checksum: "5f6c3fcbfde22533f80ccce6b56d3301")
!8 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: null, size: 64)
!9 = !DIDerivedType(tag: DW_TAG_variable, name: "__clang_vtable", scope: !10, file: !7, baseType: !8, flags: DIFlagPrivate | DIFlagArtificial | DIFlagStaticMember)
!10 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Base", scope: !11, file: !7, line: 13, size: 64, flags: DIFlagTypePassByReference | DIFlagNonTrivial, elements: !39, vtableHolder: !10)
!11 = distinct !DISubprogram(name: "foo", linkageName: "_Z3fooi", scope: !7, file: !7, line: 11, type: !12, scopeLine: 11, flags: DIFlagPrototyped, spFlags: DISPFlagDefinition, unit: !2, retainedNodes: !15)
!12 = !DISubroutineType(types: !13)
!13 = !{null, !14}
!14 = !DIBasicType(name: "int", size: 32, encoding: DW_ATE_signed)
!15 = !{!16, !10}
!16 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "LocalType", scope: !11, file: !7, line: 17, size: 128, flags: DIFlagTypePassByReference | DIFlagNonTrivial, elements: !17, vtableHolder: !10)
!17 = !{!18, !19, !34, !38}
!18 = !DIDerivedType(tag: DW_TAG_inheritance, scope: !16, baseType: !10, extraData: i32 0)
!19 = !DIDerivedType(tag: DW_TAG_member, name: "sn", scope: !16, file: !7, line: 26, baseType: !20, size: 32, offset: 64)
!20 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "NestedType", scope: !16, file: !7, line: 18, size: 32, flags: DIFlagTypePassByValue, elements: !21)
!21 = !{!22, !30}
!22 = !DIDerivedType(tag: DW_TAG_member, name: "si", scope: !20, file: !7, line: 23, baseType: !23, size: 32)
!23 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "InnerType", scope: !20, file: !7, line: 19, size: 32, flags: DIFlagTypePassByValue, elements: !24)
!24 = !{!25, !26}
!25 = !DIDerivedType(tag: DW_TAG_member, name: "z", scope: !23, file: !7, line: 20, baseType: !14, size: 32)
!26 = !DISubprogram(name: "inner_f", scope: !23, file: !7, line: 22, type: !27, scopeLine: 22, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!27 = !DISubroutineType(types: !28)
!28 = !{null, !29}
!29 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !23, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!30 = !DISubprogram(name: "nested_f", scope: !20, file: !7, line: 25, type: !31, scopeLine: 25, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!31 = !DISubroutineType(types: !32)
!32 = !{null, !33}
!33 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !20, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!34 = !DISubprogram(name: "local_f", scope: !16, file: !7, line: 28, type: !35, scopeLine: 28, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!35 = !DISubroutineType(types: !36)
!36 = !{null, !37}
!37 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !16, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!38 = !DISubprogram(name: "base_f", scope: !16, file: !7, line: 29, type: !35, scopeLine: 29, containingType: !16, virtualIndex: 0, flags: DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagLocalToUnit)
!39 = !{!40, !45, !49}
!40 = !DIDerivedType(tag: DW_TAG_member, name: "_vptr$Base", scope: !7, file: !7, baseType: !41, size: 64, flags: DIFlagArtificial)
!41 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !42, size: 64)
!42 = !DIDerivedType(tag: DW_TAG_pointer_type, name: "__vtbl_ptr_type", baseType: !43, size: 64)
!43 = !DISubroutineType(types: !44)
!44 = !{!14}
!45 = !DISubprogram(name: "base_f", scope: !10, file: !7, line: 14, type: !46, scopeLine: 14, containingType: !10, virtualIndex: 0, flags: DIFlagPrototyped, spFlags: DISPFlagPureVirtual | DISPFlagLocalToUnit)
!46 = !DISubroutineType(types: !47)
!47 = !{null, !48}
!48 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !10, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!49 = !DISubprogram(name: "~Base", scope: !10, file: !7, line: 15, type: !46, scopeLine: 15, containingType: !10, virtualIndex: 0, flags: DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagLocalToUnit)
!50 = !DIDerivedType(tag: DW_TAG_variable, name: "__clang_vtable", scope: !16, file: !7, baseType: !8, flags: DIFlagPrivate | DIFlagArtificial | DIFlagStaticMember)
!51 = !{i32 7, !"Dwarf Version", i32 5}
!52 = !{i32 2, !"Debug Info Version", i32 3}
!53 = !{i32 2, !"debugger-tuning", !"gdb"}
!54 = !{i32 8, !"PIC Level", i32 2}
!55 = !{i32 7, !"PIE Level", i32 2}
!56 = !{i32 7, !"uwtable", i32 2}
!57 = !{i32 7, !"frame-pointer", i32 2}
!58 = !{!"clang version 24.0.0git"}
!59 = distinct !DISubprogram(name: "f", linkageName: "_Z1fv", scope: !7, file: !7, line: 2, type: !60, scopeLine: 2, flags: DIFlagPrototyped, spFlags: DISPFlagDefinition, unit: !2, retainedNodes: !62)
!60 = !DISubroutineType(types: !61)
!61 = !{null}
!62 = !{!63}
!63 = distinct !DICompositeType(tag: DW_TAG_structure_type, name: "Keep", scope: !59, file: !7, line: 3, size: 32, flags: DIFlagTypePassByValue, elements: !64)
!64 = !{!65, !66}
!65 = !DIDerivedType(tag: DW_TAG_member, name: "w", scope: !63, file: !7, line: 4, baseType: !14, size: 32)
!66 = !DISubprogram(name: "keep_f", scope: !63, file: !7, line: 6, type: !67, scopeLine: 6, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!67 = !DISubroutineType(types: !68)
!68 = !{null, !69}
!69 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !63, size: 64, flags: DIFlagArtificial | DIFlagObjectPointer)
!70 = !DILocalVariable(name: "keep_var", scope: !59, file: !7, line: 7, type: !63)
!71 = !DILocation(line: 7, column: 5, scope: !59)
!72 = !DILocalVariable(name: "ptr_to_keep", scope: !59, file: !7, line: 8, type: !73)
!73 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !63, size: 64)
!74 = !DILocation(line: 8, column: 9, scope: !59)
!75 = !DILocation(line: 9, column: 3, scope: !59)
!76 = !DILocation(line: 10, column: 1, scope: !59)
!77 = !DILocalVariable(name: "x", arg: 1, scope: !11, file: !7, line: 11, type: !14)
!78 = !DILocation(line: 11, column: 14, scope: !11)
!79 = distinct !DILocation(line: 7, column: 5, scope: !59, inlinedAt: !80)
!80 = distinct !DILocation(line: 12, column: 3, scope: !11)
!81 = distinct !DILocation(line: 8, column: 9, scope: !59, inlinedAt: !80)
!82 = distinct !DILocation(line: 9, column: 3, scope: !59, inlinedAt: !80)
!83 = !DILocalVariable(name: "sl", scope: !11, file: !7, line: 30, type: !16)
!84 = !DILocation(line: 30, column: 5, scope: !11)
!85 = !DILocalVariable(name: "ptr_to_cloned", scope: !11, file: !7, line: 31, type: !86)
!86 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !20, size: 64)
!87 = !DILocation(line: 31, column: 26, scope: !11)
!88 = !DILocation(line: 32, column: 1, scope: !11)
!89 = distinct !DISubprogram(name: "LocalType", linkageName: "_ZZ3fooiEN9LocalTypeC2Ev", scope: !16, file: !7, line: 17, type: !35, scopeLine: 17, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition, unit: !2, declaration: !90, retainedNodes: !91)
!90 = !DISubprogram(name: "LocalType", scope: !16, type: !35, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!91 = !{}
!92 = !DILocalVariable(name: "this", arg: 1, scope: !89, type: !93, flags: DIFlagArtificial | DIFlagObjectPointer)
!93 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !16, size: 64)
!94 = !DILocation(line: 0, scope: !89)
!95 = !DILocation(line: 17, column: 10, scope: !89)
!96 = distinct !DISubprogram(name: "bar", linkageName: "_Z3barv", scope: !7, file: !7, line: 33, type: !60, scopeLine: 33, flags: DIFlagPrototyped, spFlags: DISPFlagDefinition, unit: !2)
!97 = !DILocation(line: 33, column: 14, scope: !96)
!98 = !DILocation(line: 33, column: 22, scope: !96)
!99 = distinct !DISubprogram(name: "Base", linkageName: "_ZZ3fooiEN4BaseC2Ev", scope: !10, file: !7, line: 13, type: !46, scopeLine: 13, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition, unit: !2, declaration: !100, retainedNodes: !91)
!100 = !DISubprogram(name: "Base", scope: !10, type: !46, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagLocalToUnit)
!101 = !DILocalVariable(name: "this", arg: 1, scope: !99, type: !102, flags: DIFlagArtificial | DIFlagObjectPointer)
!102 = !DIDerivedType(tag: DW_TAG_pointer_type, baseType: !10, size: 64)
!103 = !DILocation(line: 0, scope: !99)
!104 = !DILocation(line: 13, column: 10, scope: !99)
!105 = distinct !DISubprogram(name: "base_f", linkageName: "_ZZ3fooiEN9LocalType6base_fEv", scope: !16, file: !7, line: 29, type: !35, scopeLine: 29, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition, unit: !2, declaration: !38, retainedNodes: !91)
!106 = !DILocalVariable(name: "this", arg: 1, scope: !105, type: !93, flags: DIFlagArtificial | DIFlagObjectPointer)
!107 = !DILocation(line: 0, scope: !105)
!108 = !DILocation(line: 29, column: 29, scope: !105)
!109 = distinct !DISubprogram(name: "~LocalType", linkageName: "_ZZ3fooiEN9LocalTypeD2Ev", scope: !16, file: !7, line: 17, type: !35, scopeLine: 17, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition, unit: !2, declaration: !110, retainedNodes: !91)
!110 = !DISubprogram(name: "~LocalType", scope: !16, type: !35, containingType: !16, virtualIndex: 0, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagVirtual | DISPFlagLocalToUnit)
!111 = !DILocalVariable(name: "this", arg: 1, scope: !109, type: !93, flags: DIFlagArtificial | DIFlagObjectPointer)
!112 = !DILocation(line: 0, scope: !109)
!113 = !DILocation(line: 17, column: 10, scope: !114)
!114 = distinct !DILexicalBlock(scope: !109, file: !7, line: 17, column: 10)
!115 = !DILocation(line: 17, column: 10, scope: !109)
!116 = distinct !DISubprogram(name: "~LocalType", linkageName: "_ZZ3fooiEN9LocalTypeD0Ev", scope: !16, file: !7, line: 17, type: !35, scopeLine: 17, flags: DIFlagArtificial | DIFlagPrototyped, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition, unit: !2, declaration: !110, retainedNodes: !91)
!117 = !DILocalVariable(name: "this", arg: 1, scope: !116, type: !93, flags: DIFlagArtificial | DIFlagObjectPointer)
!118 = !DILocation(line: 0, scope: !116)
!119 = !DILocation(line: 17, column: 10, scope: !116)
!120 = distinct !DISubprogram(name: "~Base", linkageName: "_ZZ3fooiEN4BaseD2Ev", scope: !10, file: !7, line: 15, type: !46, scopeLine: 15, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition, unit: !2, declaration: !49, retainedNodes: !91)
!121 = !DILocalVariable(name: "this", arg: 1, scope: !120, type: !102, flags: DIFlagArtificial | DIFlagObjectPointer)
!122 = !DILocation(line: 0, scope: !120)
!123 = !DILocation(line: 15, column: 23, scope: !120)
!124 = distinct !DISubprogram(name: "~Base", linkageName: "_ZZ3fooiEN4BaseD0Ev", scope: !10, file: !7, line: 15, type: !46, scopeLine: 15, flags: DIFlagPrototyped, spFlags: DISPFlagLocalToUnit | DISPFlagDefinition, unit: !2, declaration: !49, retainedNodes: !91)
!125 = !DILocalVariable(name: "this", arg: 1, scope: !124, type: !102, flags: DIFlagArtificial | DIFlagObjectPointer)
!126 = !DILocation(line: 0, scope: !124)
!127 = !DILocation(line: 15, column: 23, scope: !124)
